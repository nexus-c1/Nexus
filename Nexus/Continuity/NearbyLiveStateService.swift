import Foundation
import Combine
import MultipeerConnectivity
import OSLog
import SwiftData

struct PeerLiveSnapshot: Identifiable, Sendable {
    let id: String
    let deviceID: String
    let displayName: String
    let conversationTitle: String
    let isGenerating: Bool
    let thinkingText: String?
    let transcript: [LiveProjectedTurn]
    let route: ConversationRoute
    let updatedAt: Date
}

private struct LocalLiveState: Equatable {
    let route: ConversationRoute?
    let title: String?
    let isGenerating: Bool
    let thinkingText: String?
    let transcript: [LiveProjectedTurn]
}

struct RemoteConversationPresence: Identifiable, Sendable {
    var id: UUID { conversationID }

    let conversationID: UUID
    let branchID: UUID
    let title: String
    let peerDisplayName: String
    let isGenerating: Bool
    let updatedAt: Date
}

@MainActor
final class NearbyLiveStateService: NSObject, ObservableObject {
    private static let serviceType = "nexus-live"
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "Continuity")

    @Published private(set) var peerSnapshots: [PeerLiveSnapshot] = []
    @Published private(set) var isNearbyActive = false
    @Published private(set) var lastErrorMessage: String?
    @Published private(set) var incomingStopRequestToken = 0
    @Published private(set) var incomingStopRoute: ConversationRoute?

    private let modelContainer: ModelContainer
    private let continuitySettingsStore: ContinuitySettingsStore
    private let localPeerID = MCPeerID(displayName: AppDevice.peerDisplayName)
    private let session: MCSession
    private let advertiser: MCNearbyServiceAdvertiser
    private let browser: MCNearbyServiceBrowser
    private var localRoute: ConversationRoute?
    private var localConversationTitle: String?
    private var localIsGenerating = false
    private var localThinkingText: String?
    private var localTranscript: [LiveProjectedTurn] = []
    private var lastBroadcastState: LocalLiveState?
    private var discoveryInfoByPeerName: [String: [String: String]] = [:]
    private var invitedPeerNames: Set<String> = []
    private var cancellables: Set<AnyCancellable> = []

    @available(*, unavailable, message: "Use init(modelContainer:continuitySettingsStore:)")
    override init() {
        preconditionFailure("Use init(modelContainer:continuitySettingsStore:)")
    }

    init(modelContainer: ModelContainer, continuitySettingsStore: ContinuitySettingsStore) {
        self.modelContainer = modelContainer
        self.continuitySettingsStore = continuitySettingsStore
        self.session = MCSession(peer: localPeerID, securityIdentity: nil, encryptionPreference: .required)
        self.advertiser = MCNearbyServiceAdvertiser(
            peer: localPeerID,
            discoveryInfo: [
                "deviceID": AppDevice.currentID,
                "platform": AppDevice.platformName,
                "appVersion": AppDevice.appVersion,
                "buildNumber": AppDevice.buildNumber,
                "capabilityTier": AppDevice.capabilityTier
            ],
            serviceType: Self.serviceType
        )
        self.browser = MCNearbyServiceBrowser(peer: localPeerID, serviceType: Self.serviceType)

        super.init()

        session.delegate = self
        advertiser.delegate = self
        browser.delegate = self
        continuitySettingsStore.$nearbyDiscoveryEnabled
            .removeDuplicates()
            .sink { [weak self] isEnabled in
                self?.applyNearbyDiscoveryState(isEnabled)
            }
            .store(in: &cancellables)

        persistPeerHeartbeat(
            deviceID: AppDevice.currentID,
            platform: AppDevice.platformName,
            appVersion: AppDevice.appVersion,
            buildNumber: AppDevice.buildNumber,
            capabilityTier: AppDevice.capabilityTier
        )
    }

    deinit {
        advertiser.stopAdvertisingPeer()
        browser.stopBrowsingForPeers()
        session.disconnect()
    }

    var hasPublishedLocalState: Bool {
        localRoute != nil || localConversationTitle != nil || localTranscript.isEmpty == false || localIsGenerating || localThinkingText != nil
    }

    func updateLocalRoute(
        _ route: ConversationRoute?,
        title: String?,
        isGenerating: Bool,
        transcript: [ProjectedTurn] = [],
        thinkingText: String? = nil
    ) {
        localRoute = route
        localConversationTitle = title
        localIsGenerating = isGenerating
        localThinkingText = thinkingText
        localTranscript = transcript.map(LiveProjectedTurn.init)
        let localState = LocalLiveState(
            route: route,
            title: title,
            isGenerating: isGenerating,
            thinkingText: thinkingText,
            transcript: localTranscript
        )
        Self.logger.debug("nearby updateLocalRoute active=\(self.isNearbyActive, privacy: .public) conversation=\(route?.conversationID.uuidString ?? "nil", privacy: .public) branch=\(route?.branchID.uuidString ?? "nil", privacy: .public) turn=\(route?.turnID?.uuidString ?? "nil", privacy: .public)")
        guard let route, isNearbyActive else {
            lastBroadcastState = route == nil ? nil : localState
            return
        }

        guard lastBroadcastState != localState else {
            Self.logger.debug("nearby broadcast skipped unchanged conversation=\(route.conversationID.uuidString, privacy: .public)")
            return
        }
        lastBroadcastState = localState

        broadcast(
            LiveStateEnvelope(
                deviceID: AppDevice.currentID,
                displayName: AppDevice.peerDisplayName,
                platform: AppDevice.platformName,
                appVersion: AppDevice.appVersion,
                buildNumber: AppDevice.buildNumber,
                capabilityTier: AppDevice.capabilityTier,
                conversationTitle: title ?? "Live Conversation",
                isGenerating: isGenerating,
                thinkingText: thinkingText,
                transcript: transcript.map(LiveProjectedTurn.init),
                route: route,
                updatedAt: .now
            )
        )
    }

    private func applyNearbyDiscoveryState(_ isEnabled: Bool) {
        if isEnabled {
            lastErrorMessage = nil
            advertiser.startAdvertisingPeer()
            browser.startBrowsingForPeers()
            isNearbyActive = true
        } else {
            advertiser.stopAdvertisingPeer()
            browser.stopBrowsingForPeers()
            session.disconnect()
            isNearbyActive = false
            lastBroadcastState = nil
            peerSnapshots.removeAll()
            invitedPeerNames.removeAll()
            discoveryInfoByPeerName.removeAll()
            incomingStopRoute = nil
        }
    }

    func snapshots(for conversationID: UUID) -> [PeerLiveSnapshot] {
        peerSnapshots
            .filter { $0.route.conversationID == conversationID }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func remoteConversationPresences(excluding localConversationIDs: Set<UUID>) -> [RemoteConversationPresence] {
        let latestByConversation = Dictionary(
            peerSnapshots.map { ($0.route.conversationID, $0) },
            uniquingKeysWith: { current, candidate in
                current.updatedAt >= candidate.updatedAt ? current : candidate
            }
        )

        return latestByConversation.values
            .filter { localConversationIDs.contains($0.route.conversationID) == false }
            .map {
                RemoteConversationPresence(
                    conversationID: $0.route.conversationID,
                    branchID: $0.route.branchID,
                    title: $0.conversationTitle,
                    peerDisplayName: $0.displayName,
                    isGenerating: $0.isGenerating,
                    updatedAt: $0.updatedAt
                )
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func requestRemoteStop(for route: ConversationRoute) {
        guard session.connectedPeers.isEmpty == false,
              let data = try? JSONEncoder().encode(
                LiveControlEnvelope(
                    kind: .stopGeneration,
                    deviceID: AppDevice.currentID,
                    route: route,
                    updatedAt: .now
                )
              ) else {
            return
        }

        do {
            try session.send(data, toPeers: session.connectedPeers, with: .reliable)
            Self.logger.debug("nearby stop sent peers=\(self.session.connectedPeers.count, privacy: .public) conversation=\(route.conversationID.uuidString, privacy: .public) branch=\(route.branchID.uuidString, privacy: .public)")
        } catch {
            lastErrorMessage = error.localizedDescription
            Self.logger.error("nearby stop failed conversation=\(route.conversationID.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
        }
    }

    func consumeIncomingStopRequest(for conversationID: UUID, branchID: UUID?) {
        guard incomingStopRoute?.conversationID == conversationID else {
            return
        }
        if let branchID, incomingStopRoute?.branchID != branchID {
            return
        }
        incomingStopRoute = nil
    }

    private func broadcast(_ envelope: LiveStateEnvelope) {
        guard session.connectedPeers.isEmpty == false,
              let data = try? JSONEncoder().encode(envelope) else {
            Self.logger.debug("nearby broadcast skipped connectedPeers=\(self.session.connectedPeers.count, privacy: .public) conversation=\(envelope.route.conversationID.uuidString, privacy: .public)")
            return
        }

        do {
            try session.send(data, toPeers: session.connectedPeers, with: .reliable)
            Self.logger.debug("nearby broadcast sent peers=\(self.session.connectedPeers.count, privacy: .public) conversation=\(envelope.route.conversationID.uuidString, privacy: .public) branch=\(envelope.route.branchID.uuidString, privacy: .public)")
        } catch {
            lastErrorMessage = error.localizedDescription
            Self.logger.error("nearby broadcast failed conversation=\(envelope.route.conversationID.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
        }
    }

    private func sendCurrentRoute(to peerID: MCPeerID) {
        guard let localRoute,
              let data = try? JSONEncoder().encode(
                LiveStateEnvelope(
                    deviceID: AppDevice.currentID,
                    displayName: AppDevice.peerDisplayName,
                    platform: AppDevice.platformName,
                    appVersion: AppDevice.appVersion,
                    buildNumber: AppDevice.buildNumber,
                    capabilityTier: AppDevice.capabilityTier,
                    conversationTitle: localConversationTitle ?? "Live Conversation",
                    isGenerating: localIsGenerating,
                    thinkingText: localThinkingText,
                    transcript: localTranscript,
                    route: localRoute,
                    updatedAt: .now
                )
              ) else {
            return
        }

        do {
            try session.send(data, toPeers: [peerID], with: .reliable)
        } catch {
            lastErrorMessage = error.localizedDescription
            Self.logger.error("nearby initial sync failed peer=\(peerID.displayName, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
        }
    }

    private func shouldInvitePeer(_ peerID: MCPeerID, discoveryInfo: [String: String]?) -> Bool {
        if let remoteDeviceID = discoveryInfo?["deviceID"] {
            return AppDevice.currentID.localizedCompare(remoteDeviceID) == .orderedAscending
        }

        return localPeerID.displayName.localizedCompare(peerID.displayName) == .orderedAscending
    }

    private func handleReceivedEnvelope(_ envelope: LiveStateEnvelope, peerID: MCPeerID) {
        Self.logger.debug("nearby received route peer=\(peerID.displayName, privacy: .public) conversation=\(envelope.route.conversationID.uuidString, privacy: .public) branch=\(envelope.route.branchID.uuidString, privacy: .public) turn=\(envelope.route.turnID?.uuidString ?? "nil", privacy: .public)")
        let snapshot = PeerLiveSnapshot(
            id: peerID.displayName,
            deviceID: envelope.deviceID,
            displayName: envelope.displayName,
            conversationTitle: envelope.conversationTitle,
            isGenerating: envelope.isGenerating,
            thinkingText: envelope.thinkingText,
            transcript: envelope.transcript,
            route: envelope.route,
            updatedAt: envelope.updatedAt
        )
        if let existingSnapshot = peerSnapshots.first(where: { $0.id == snapshot.id }),
           existingSnapshot.updatedAt >= snapshot.updatedAt {
            persistPeerHeartbeat(
                deviceID: envelope.deviceID,
                platform: envelope.platform,
                appVersion: envelope.appVersion,
                buildNumber: envelope.buildNumber,
                capabilityTier: envelope.capabilityTier
            )
            return
        }
        peerSnapshots.removeAll { $0.id == snapshot.id }
        peerSnapshots.append(snapshot)
        peerSnapshots.sort { $0.updatedAt > $1.updatedAt }

        persistPeerHeartbeat(
            deviceID: envelope.deviceID,
            platform: envelope.platform,
            appVersion: envelope.appVersion,
            buildNumber: envelope.buildNumber,
            capabilityTier: envelope.capabilityTier
        )
    }

    private func removePeer(_ peerID: MCPeerID) {
        invitedPeerNames.remove(peerID.displayName)
        discoveryInfoByPeerName[peerID.displayName] = nil
        peerSnapshots.removeAll { $0.id == peerID.displayName }
    }

    private func persistPeerHeartbeat(
        deviceID: String,
        platform: String,
        appVersion: String,
        buildNumber: String,
        capabilityTier: String
    ) {
        let context = ModelContext(modelContainer)
        let descriptor = FetchDescriptor<DevicePeerState>(
            predicate: #Predicate { $0.deviceID == deviceID }
        )

        let peerState = (try? context.fetch(descriptor).first) ?? DevicePeerState(
            deviceID: deviceID,
            platform: platform,
            appVersion: appVersion,
            buildNumber: buildNumber,
            capabilityTier: capabilityTier
        )

        peerState.platform = platform
        peerState.lastSeenAt = .now
        peerState.appVersion = appVersion
        peerState.buildNumber = buildNumber
        peerState.capabilityTier = capabilityTier

        if peerState.modelContext == nil {
            context.insert(peerState)
        }

        try? context.save()
    }

    private func handleReceivedControl(_ envelope: LiveControlEnvelope, peerID: MCPeerID) {
        switch envelope.kind {
        case .stopGeneration:
            Self.logger.debug("nearby stop received peer=\(peerID.displayName, privacy: .public) conversation=\(envelope.route.conversationID.uuidString, privacy: .public) branch=\(envelope.route.branchID.uuidString, privacy: .public)")
            incomingStopRoute = envelope.route
            incomingStopRequestToken += 1
        }
    }
}

extension NearbyLiveStateService: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(
        _ advertiser: MCNearbyServiceAdvertiser,
        didReceiveInvitationFromPeer peerID: MCPeerID,
        withContext context: Data?,
        invitationHandler: @escaping (Bool, MCSession?) -> Void
    ) {
        Task { @MainActor in
            guard self.isNearbyActive else {
                invitationHandler(false, nil)
                return
            }
            invitationHandler(true, self.session)
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        Task { @MainActor in
            self.lastErrorMessage = error.localizedDescription
            Self.logger.error("Nearby advertising failed: \(error.localizedDescription, privacy: .public)")
            self.applyNearbyDiscoveryState(false)
        }
    }
}

extension NearbyLiveStateService: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(
        _ browser: MCNearbyServiceBrowser,
        foundPeer peerID: MCPeerID,
        withDiscoveryInfo info: [String: String]?
    ) {
        Task { @MainActor in
            guard isNearbyActive,
                  peerID != localPeerID,
                  invitedPeerNames.contains(peerID.displayName) == false,
                  session.connectedPeers.contains(peerID) == false else {
                return
            }

            discoveryInfoByPeerName[peerID.displayName] = info
            guard shouldInvitePeer(peerID, discoveryInfo: info) else {
                Self.logger.debug("nearby waiting for remote invite peer=\(peerID.displayName, privacy: .public)")
                return
            }
            invitedPeerNames.insert(peerID.displayName)
            browser.invitePeer(peerID, to: session, withContext: nil, timeout: 10)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in
            removePeer(peerID)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        Task { @MainActor in
            self.lastErrorMessage = error.localizedDescription
            Self.logger.error("Nearby browsing failed: \(error.localizedDescription, privacy: .public)")
            self.applyNearbyDiscoveryState(false)
        }
    }
}

extension NearbyLiveStateService: MCSessionDelegate {
    nonisolated func session(
        _ session: MCSession,
        didReceiveCertificate certificate: [Any]?,
        fromPeer peerID: MCPeerID,
        certificateHandler: @escaping (Bool) -> Void
    ) {
        certificateHandler(true)
    }

    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            switch state {
            case .connected:
                invitedPeerNames.remove(peerID.displayName)
                sendCurrentRoute(to: peerID)
                if let info = discoveryInfoByPeerName[peerID.displayName],
                   let deviceID = info["deviceID"] {
                    persistPeerHeartbeat(
                        deviceID: deviceID,
                        platform: info["platform"] ?? "Apple",
                        appVersion: info["appVersion"] ?? "",
                        buildNumber: info["buildNumber"] ?? "",
                        capabilityTier: info["capabilityTier"] ?? ""
                    )
                }
            case .notConnected:
                removePeer(peerID)
            case .connecting:
                break
            @unknown default:
                break
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in
            if let control = try? JSONDecoder().decode(LiveControlEnvelope.self, from: data) {
                handleReceivedControl(control, peerID: peerID)
                return
            }
            guard let envelope = try? JSONDecoder().decode(LiveStateEnvelope.self, from: data) else {
                Self.logger.error("Failed to decode nearby payload from peer \(peerID.displayName, privacy: .public). Bytes: \(data.count)")
                return
            }
            handleReceivedEnvelope(envelope, peerID: peerID)
        }
    }

    nonisolated func session(
        _ session: MCSession,
        didReceive stream: InputStream,
        withName streamName: String,
        fromPeer peerID: MCPeerID
    ) {}

    nonisolated func session(
        _ session: MCSession,
        didStartReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        with progress: Progress
    ) {}

    nonisolated func session(
        _ session: MCSession,
        didFinishReceivingResourceWithName resourceName: String,
        fromPeer peerID: MCPeerID,
        at localURL: URL?,
        withError error: Error?
    ) {}
}

struct LiveProjectedMessagePart: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let ordinal: Int
    let partType: MessagePartType
    let text: String?

    init(id: UUID, ordinal: Int, partType: MessagePartType, text: String?) {
        self.id = id
        self.ordinal = ordinal
        self.partType = partType
        self.text = text
    }

    init(_ part: ProjectedMessagePart) {
        self.init(id: part.id, ordinal: part.ordinal, partType: part.partType, text: part.text)
    }

    var projectedValue: ProjectedMessagePart {
        ProjectedMessagePart(
            id: id,
            ordinal: ordinal,
            partType: partType,
            text: text,
            blobRef: nil,
            metadataJSON: nil
        )
    }
}

struct LiveProjectedTurn: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let role: TurnRole
    let status: TurnStatus
    let createdAt: Date
    let contentPreview: String
    let parts: [LiveProjectedMessagePart]

    init(
        id: UUID,
        role: TurnRole,
        status: TurnStatus,
        createdAt: Date,
        contentPreview: String,
        parts: [LiveProjectedMessagePart]
    ) {
        self.id = id
        self.role = role
        self.status = status
        self.createdAt = createdAt
        self.contentPreview = contentPreview
        self.parts = parts
    }

    init(_ turn: ProjectedTurn) {
        self.init(
            id: turn.id,
            role: turn.role,
            status: turn.status,
            createdAt: turn.createdAt,
            contentPreview: turn.contentPreview,
            parts: turn.parts.map { part in
                LiveProjectedMessagePart(
                    id: part.id,
                    ordinal: part.ordinal,
                    partType: part.partType,
                    text: part.text
                )
            }
        )
    }

    var projectedValue: ProjectedTurn {
        ProjectedTurn(
            id: id,
            role: role,
            status: status,
            createdAt: createdAt,
            contentPreview: contentPreview,
            parts: parts.map(\.projectedValue)
        )
    }
}

private struct LiveStateEnvelope: Codable {
    let deviceID: String
    let displayName: String
    let platform: String
    let appVersion: String
    let buildNumber: String
    let capabilityTier: String
    let conversationTitle: String
    let isGenerating: Bool
    let thinkingText: String?
    let transcript: [LiveProjectedTurn]
    let route: ConversationRoute
    let updatedAt: Date
}

private struct LiveControlEnvelope: Codable {
    enum Kind: String, Codable {
        case stopGeneration
    }

    let kind: Kind
    let deviceID: String
    let route: ConversationRoute
    let updatedAt: Date
}

extension NearbyLiveStateService {
    func _testingApplyNearbyDiscoveryState(_ isEnabled: Bool) {
        applyNearbyDiscoveryState(isEnabled)
    }

    func _testingReceiveEnvelope(
        deviceID: String,
        peerDisplayName: String,
        platform: String = "Apple",
        appVersion: String = "1.0",
        buildNumber: String = "1",
        capabilityTier: String = "standard",
        conversationTitle: String,
        isGenerating: Bool,
        thinkingText: String? = nil,
        transcript: [LiveProjectedTurn] = [],
        route: ConversationRoute,
        updatedAt: Date
    ) {
        handleReceivedEnvelope(
            LiveStateEnvelope(
                deviceID: deviceID,
                displayName: peerDisplayName,
                platform: platform,
                appVersion: appVersion,
                buildNumber: buildNumber,
                capabilityTier: capabilityTier,
                conversationTitle: conversationTitle,
                isGenerating: isGenerating,
                thinkingText: thinkingText,
                transcript: transcript,
                route: route,
                updatedAt: updatedAt
            ),
            peerID: MCPeerID(displayName: peerDisplayName)
        )
    }

    func _testingReceiveStopRequest(route: ConversationRoute) {
        handleReceivedControl(
            LiveControlEnvelope(
                kind: .stopGeneration,
                deviceID: "test-device",
                route: route,
                updatedAt: .now
            ),
            peerID: MCPeerID(displayName: "Test Peer")
        )
    }
}
