import Foundation
import OSLog
import SwiftData

enum PersistenceStorageMode: String, Sendable {
    case cloudKit
    case localPersistent
    case inMemory
}

struct ICloudRuntimeStatus: Sendable {
    let containerIdentifier: String?
    let isCapabilityConfigured: Bool
    let userRequestedSyncAtLaunch: Bool
    let isCloudKitRuntimeEnabled: Bool
    let storageMode: PersistenceStorageMode
    let launchErrorMessage: String?

    var isUsingLocalFallback: Bool {
        userRequestedSyncAtLaunch && isCapabilityConfigured && storageMode != .cloudKit
    }

    var isKeyValueStoreConfigured: Bool {
        isCapabilityConfigured
    }
}

enum PersistenceController {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "Persistence")
    private static let bootstrap = makeBootstrap()
    static let runtimeStatus = bootstrap.status
    static let runtimeCloudKitEnabled = runtimeStatus.isCloudKitRuntimeEnabled
    static let sharedModelContainer: ModelContainer = bootstrap.modelContainer

    static func makeModelContainer(isStoredInMemoryOnly: Bool = false) -> ModelContainer {
        makeBootstrap(isStoredInMemoryOnly: isStoredInMemoryOnly).modelContainer
    }

    private static func makeBootstrap(isStoredInMemoryOnly: Bool = false) -> (modelContainer: ModelContainer, status: ICloudRuntimeStatus) {
        let schema = Schema([
            Project.self,
            Conversation.self,
            Branch.self,
            Turn.self,
            MessagePart.self,
            GenerationRun.self,
            ToolCall.self,
            ToolResult.self,
            AuditHistoryEntry.self,
            SummaryCheckpoint.self,
            ActivitySnapshot.self,
            MergeRecord.self,
            DevicePeerState.self,
            ModelServiceSettings.self,
            WalletPassRecord.self,
            LocalRuntimeProviderSource.self,
            LocalRuntimeModelAsset.self,
            WorkshopPromptPackage.self,
            WorkshopSkillPackage.self,
        ])

        let wantsCloudSync = (UserDefaults.standard.object(forKey: "continuity.iCloudStorageEnabled") as? Bool) ?? true
        let containerIdentifier = configuredICloudContainerIdentifier()
        let canAttemptCloudKit = isStoredInMemoryOnly == false && wantsCloudSync && containerIdentifier != nil

        if canAttemptCloudKit {
            let cloudConfiguration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .automatic
            )

            do {
                return (
                    try ModelContainer(for: schema, configurations: [cloudConfiguration]),
                    ICloudRuntimeStatus(
                        containerIdentifier: containerIdentifier,
                        isCapabilityConfigured: true,
                        userRequestedSyncAtLaunch: wantsCloudSync,
                        isCloudKitRuntimeEnabled: true,
                        storageMode: .cloudKit,
                        launchErrorMessage: nil
                    )
                )
            } catch {
                logger.error("CloudKit-backed SwiftData bootstrap failed, falling back to local storage: \(error.localizedDescription, privacy: .public)")
                let localFallback = makeLocalPersistentBootstrap(
                    schema: schema,
                    containerIdentifier: containerIdentifier,
                    wantsCloudSync: wantsCloudSync,
                    errorMessage: cloudKitBootstrapErrorMessage(for: error, containerIdentifier: containerIdentifier)
                )
                if let localFallback {
                    return localFallback
                }
            }
        }

        if let localBootstrap = makeLocalPersistentBootstrap(
            schema: schema,
            containerIdentifier: containerIdentifier,
            wantsCloudSync: wantsCloudSync,
            errorMessage: nil
        ) {
            return localBootstrap
        }

        logger.error("Falling back to in-memory SwiftData container after persistent store bootstrap failure.")
        let fallbackConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        do {
            return (
                try ModelContainer(for: schema, configurations: [fallbackConfiguration]),
                ICloudRuntimeStatus(
                    containerIdentifier: containerIdentifier,
                    isCapabilityConfigured: containerIdentifier != nil,
                    userRequestedSyncAtLaunch: wantsCloudSync,
                    isCloudKitRuntimeEnabled: false,
                    storageMode: .inMemory,
                    launchErrorMessage: "Persistent storage could not be initialized. Nexus is using temporary in-memory storage for this launch."
                )
            )
        } catch {
            preconditionFailure("Could not create ModelContainer: \(error)")
        }
    }

    private static func makeLocalPersistentBootstrap(
        schema: Schema,
        containerIdentifier: String?,
        wantsCloudSync: Bool,
        errorMessage: String?
    ) -> (modelContainer: ModelContainer, status: ICloudRuntimeStatus)? {
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )

        do {
            return (
                try ModelContainer(for: schema, configurations: [configuration]),
                ICloudRuntimeStatus(
                    containerIdentifier: containerIdentifier,
                    isCapabilityConfigured: containerIdentifier != nil,
                    userRequestedSyncAtLaunch: wantsCloudSync,
                    isCloudKitRuntimeEnabled: false,
                    storageMode: .localPersistent,
                    launchErrorMessage: errorMessage
                )
            )
        } catch {
            logger.error("Local persistent SwiftData bootstrap failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private static func configuredICloudContainerIdentifier() -> String? {
        if let containers = Bundle.main.object(forInfoDictionaryKey: "NSUbiquitousContainers") as? [String: Any],
           let identifier = containers.keys.sorted().first {
            return resolveContainerIdentifierPlaceholder(identifier)
        }

        guard let bundleIdentifier = Bundle.main.bundleIdentifier else {
            return nil
        }
        return "iCloud.\(bundleIdentifier)"
    }

    private static func resolveContainerIdentifierPlaceholder(_ rawIdentifier: String) -> String {
        guard rawIdentifier.contains("$(CFBundleIdentifier)") else {
            return rawIdentifier
        }

        let bundleIdentifier = Bundle.main.bundleIdentifier ?? ""
        return rawIdentifier.replacingOccurrences(of: "$(CFBundleIdentifier)", with: bundleIdentifier)
    }

    private static func cloudKitBootstrapErrorMessage(for error: Error, containerIdentifier: String?) -> String {
        let resolvedContainer = containerIdentifier ?? "the configured iCloud container"
        let rawMessage = error.localizedDescription

        if rawMessage.contains("SwiftDataError") || rawMessage == "The operation couldn’t be completed. (SwiftData.SwiftDataError error 1.)" {
            return "CloudKit storage could not start for \(resolvedContainer). Nexus is using local on-device SwiftData storage for now, while iCloud Drive and iCloud key-value sync remain available."
        }

        return "CloudKit storage could not start for \(resolvedContainer): \(rawMessage). Nexus is using local on-device SwiftData storage for now."
    }
}

@MainActor
enum PersistentStoreRepairService {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "PersistentStoreRepair")

    struct Report {
        private(set) var removedCounts: [String: Int] = [:]

        mutating func record(_ category: String, removed: Int) {
            guard removed > 0 else {
                return
            }
            removedCounts[category] = removed
        }

        var totalRemoved: Int {
            removedCounts.values.reduce(0, +)
        }
    }

    static func repairIfNeeded(modelContext: ModelContext) {
        do {
            let report = try repair(modelContext: modelContext)
            guard report.totalRemoved > 0 else {
                return
            }
            let summary = report.removedCounts
                .sorted { $0.key < $1.key }
                .map { "\($0.key)=\($0.value)" }
                .joined(separator: ", ")
            logger.warning("Removed duplicate records from persistent store: \(summary, privacy: .public)")
        } catch {
            logger.error("Persistent store repair failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func repair(modelContext: ModelContext) throws -> Report {
        var report = Report()

        report.record("ModelServiceSettings.singletonID", removed: try deduplicateModelServiceSettings(modelContext: modelContext))
        report.record("Project.id", removed: try deduplicateByID(fetch: FetchDescriptor<Project>(), id: \.id, modelContext: modelContext) { current, candidate in
            chooseNewer(current: current, candidate: candidate, updatedAt: \.updatedAt, createdAt: \.createdAt)
        })
        report.record("Conversation.id", removed: try deduplicateByID(fetch: FetchDescriptor<Conversation>(), id: \.id, modelContext: modelContext) { current, candidate in
            chooseNewer(current: current, candidate: candidate, updatedAt: \.updatedAt, createdAt: \.createdAt)
        })
        report.record("Branch.id", removed: try deduplicateByID(fetch: FetchDescriptor<Branch>(), id: \.id, modelContext: modelContext) { current, candidate in
            chooseNewer(current: current, candidate: candidate, updatedAt: \.updatedAt, createdAt: \.createdAt)
        })
        report.record("Turn.id", removed: try deduplicateByID(fetch: FetchDescriptor<Turn>(), id: \.id, modelContext: modelContext) { current, candidate in
            chooseNewer(current: current, candidate: candidate, updatedAt: \.updatedAt, createdAt: \.createdAt)
        })
        report.record("MessagePart.id", removed: try deduplicateByID(fetch: FetchDescriptor<MessagePart>(), id: \.id, modelContext: modelContext) { current, candidate in
            choosePreferredMessagePart(current: current, candidate: candidate)
        })
        report.record("GenerationRun.id", removed: try deduplicateByID(fetch: FetchDescriptor<GenerationRun>(), id: \.id, modelContext: modelContext) { current, candidate in
            choosePreferredGenerationRun(current: current, candidate: candidate)
        })
        report.record("ToolCall.id", removed: try deduplicateByID(fetch: FetchDescriptor<ToolCall>(), id: \.id, modelContext: modelContext) { current, candidate in
            choosePreferredToolCall(current: current, candidate: candidate)
        })
        report.record("ToolResult.id", removed: try deduplicateByID(fetch: FetchDescriptor<ToolResult>(), id: \.id, modelContext: modelContext) { current, candidate in
            choosePreferredToolResult(current: current, candidate: candidate)
        })
        report.record("ToolResult.toolCallID", removed: try deduplicateToolResultsByToolCallID(modelContext: modelContext))
        report.record("SummaryCheckpoint.id", removed: try deduplicateByID(fetch: FetchDescriptor<SummaryCheckpoint>(), id: \.id, modelContext: modelContext) { current, candidate in
            chooseNewer(current: current, candidate: candidate, updatedAt: \.createdAt, createdAt: \.createdAt)
        })
        report.record("ActivitySnapshot.id", removed: try deduplicateByID(fetch: FetchDescriptor<ActivitySnapshot>(), id: \.id, modelContext: modelContext) { current, candidate in
            chooseNewer(current: current, candidate: candidate, updatedAt: \.createdAt, createdAt: \.createdAt)
        })
        report.record("MergeRecord.id", removed: try deduplicateByID(fetch: FetchDescriptor<MergeRecord>(), id: \.id, modelContext: modelContext) { current, candidate in
            chooseNewer(current: current, candidate: candidate, updatedAt: \.createdAt, createdAt: \.createdAt)
        })
        report.record("DevicePeerState.id", removed: try deduplicateByID(fetch: FetchDescriptor<DevicePeerState>(), id: \.id, modelContext: modelContext) { current, candidate in
            chooseNewer(current: current, candidate: candidate, updatedAt: \.lastSeenAt, createdAt: \.lastSeenAt)
        })
        report.record("LocalRuntimeProviderSource.id", removed: try deduplicateByID(fetch: FetchDescriptor<LocalRuntimeProviderSource>(), id: \.id, modelContext: modelContext) { current, candidate in
            chooseNewer(current: current, candidate: candidate, updatedAt: \.updatedAt, createdAt: \.createdAt)
        })
        report.record("LocalRuntimeModelAsset.id", removed: try deduplicateByID(fetch: FetchDescriptor<LocalRuntimeModelAsset>(), id: \.id, modelContext: modelContext) { current, candidate in
            choosePreferredLocalRuntimeModelAsset(current: current, candidate: candidate)
        })
        report.record("LocalRuntimeModelAsset.localFilePath", removed: try deduplicateLocalRuntimeModelAssetsByPath(modelContext: modelContext))
        report.record("LocalRuntimeModelAsset.runtimeModelIdentifier", removed: try deduplicateLocalRuntimeModelAssetsByIdentifier(modelContext: modelContext))

        if report.totalRemoved > 0 {
            try modelContext.save()
        }
        return report
    }

    private static func deduplicateModelServiceSettings(modelContext: ModelContext) throws -> Int {
        let records = try modelContext.fetch(FetchDescriptor<ModelServiceSettings>())
        return deduplicate(records, in: modelContext, by: { $0.singletonID }) { current, candidate in
            chooseNewer(current: current, candidate: candidate, updatedAt: \.updatedAt, createdAt: \.createdAt)
        }
    }

    private static func deduplicateToolResultsByToolCallID(modelContext: ModelContext) throws -> Int {
        let records = try modelContext.fetch(FetchDescriptor<ToolResult>())
        return deduplicate(records, in: modelContext, by: \.toolCallID) { current, candidate in
            choosePreferredToolResult(current: current, candidate: candidate)
        }
    }

    private static func deduplicateLocalRuntimeModelAssetsByPath(modelContext: ModelContext) throws -> Int {
        let records = try modelContext.fetch(FetchDescriptor<LocalRuntimeModelAsset>())
        return deduplicate(records, in: modelContext, by: { model in
            normalizedPathKey(model.localFilePath)
        }) { current, candidate in
            let winner = choosePreferredLocalRuntimeModelAsset(current: current, candidate: candidate)
            let loser = winner === current ? candidate : current
            mergeLocalRuntimeModelAsset(winner, from: loser)
            return winner
        }
    }

    private static func deduplicateLocalRuntimeModelAssetsByIdentifier(modelContext: ModelContext) throws -> Int {
        let records = try modelContext.fetch(FetchDescriptor<LocalRuntimeModelAsset>())
        return deduplicate(records, in: modelContext, by: { model in
            normalizedIdentifierKey(model.runtimeModelIdentifier)
        }) { current, candidate in
            let winner = choosePreferredLocalRuntimeModelAsset(current: current, candidate: candidate)
            let loser = winner === current ? candidate : current
            mergeLocalRuntimeModelAsset(winner, from: loser)
            return winner
        }
    }

    private static func deduplicateByID<Record: PersistentModel & AnyObject, Key: Hashable>(
        fetch descriptor: FetchDescriptor<Record>,
        id keyPath: KeyPath<Record, Key>,
        modelContext: ModelContext,
        choose: (Record, Record) -> Record
    ) throws -> Int {
        let records = try modelContext.fetch(descriptor)
        return deduplicate(records, in: modelContext, by: keyPath, choose: choose)
    }

    private static func deduplicate<Record: PersistentModel & AnyObject, Key: Hashable>(
        _ records: [Record],
        in modelContext: ModelContext,
        by key: (Record) -> Key?,
        choose: (Record, Record) -> Record
    ) -> Int {
        var winners: [Key: Record] = [:]
        var recordsToDelete: [Record] = []
        recordsToDelete.reserveCapacity(records.count / 2)

        for record in records {
            guard let key = key(record) else {
                continue
            }
            guard let current = winners[key] else {
                winners[key] = record
                continue
            }

            let winner = choose(current, record)
            let loser = winner === current ? record : current
            winners[key] = winner
            recordsToDelete.append(loser)
        }

        for record in recordsToDelete {
            modelContext.delete(record)
        }
        return recordsToDelete.count
    }

    private static func deduplicate<Record: PersistentModel & AnyObject, Key: Hashable>(
        _ records: [Record],
        in modelContext: ModelContext,
        by keyPath: KeyPath<Record, Key>,
        choose: (Record, Record) -> Record
    ) -> Int {
        deduplicate(records, in: modelContext, by: { $0[keyPath: keyPath] }, choose: choose)
    }

    private static func chooseNewer<Record>(
        current: Record,
        candidate: Record,
        updatedAt: KeyPath<Record, Date>,
        createdAt: KeyPath<Record, Date>
    ) -> Record {
        let currentUpdatedAt = current[keyPath: updatedAt]
        let candidateUpdatedAt = candidate[keyPath: updatedAt]
        if candidateUpdatedAt != currentUpdatedAt {
            return candidateUpdatedAt > currentUpdatedAt ? candidate : current
        }

        let currentCreatedAt = current[keyPath: createdAt]
        let candidateCreatedAt = candidate[keyPath: createdAt]
        return candidateCreatedAt >= currentCreatedAt ? candidate : current
    }

    private static func choosePreferredMessagePart(current: MessagePart, candidate: MessagePart) -> MessagePart {
        if current.ordinal != candidate.ordinal {
            return candidate.ordinal > current.ordinal ? candidate : current
        }
        let currentScore = preferenceScore(forOptionalString: current.text) + preferenceScore(forOptionalString: current.blobRef)
        let candidateScore = preferenceScore(forOptionalString: candidate.text) + preferenceScore(forOptionalString: candidate.blobRef)
        if candidateScore != currentScore {
            return candidateScore > currentScore ? candidate : current
        }
        return candidate
    }

    private static func choosePreferredGenerationRun(current: GenerationRun, candidate: GenerationRun) -> GenerationRun {
        let currentScore = preferenceScore(forOptionalString: current.capturedThinkingText) + (current.endedAt == nil ? 0 : 2)
        let candidateScore = preferenceScore(forOptionalString: candidate.capturedThinkingText) + (candidate.endedAt == nil ? 0 : 2)
        if candidateScore != currentScore {
            return candidateScore > currentScore ? candidate : current
        }
        return chooseNewer(current: current, candidate: candidate, updatedAt: \.startedAt, createdAt: \.startedAt)
    }

    private static func choosePreferredToolCall(current: ToolCall, candidate: ToolCall) -> ToolCall {
        let currentScore = (current.completedAt == nil ? 0 : 2) + preferenceScore(for: current.status)
        let candidateScore = (candidate.completedAt == nil ? 0 : 2) + preferenceScore(for: candidate.status)
        if candidateScore != currentScore {
            return candidateScore > currentScore ? candidate : current
        }
        return chooseNewer(current: current, candidate: candidate, updatedAt: \.invokedAt, createdAt: \.invokedAt)
    }

    private static func choosePreferredToolResult(current: ToolResult, candidate: ToolResult) -> ToolResult {
        let currentScore = preferenceScore(forOptionalData: current.outputJSON)
            + preferenceScore(forOptionalString: current.errorText)
            + preferenceScore(forOptionalString: current.resultSummary)
        let candidateScore = preferenceScore(forOptionalData: candidate.outputJSON)
            + preferenceScore(forOptionalString: candidate.errorText)
            + preferenceScore(forOptionalString: candidate.resultSummary)
        if candidateScore != currentScore {
            return candidateScore > currentScore ? candidate : current
        }
        return candidate
    }

    private static func choosePreferredLocalRuntimeModelAsset(
        current: LocalRuntimeModelAsset,
        candidate: LocalRuntimeModelAsset
    ) -> LocalRuntimeModelAsset {
        let currentScore = localRuntimeModelPreferenceScore(current)
        let candidateScore = localRuntimeModelPreferenceScore(candidate)
        if candidateScore != currentScore {
            return candidateScore > currentScore ? candidate : current
        }
        return chooseNewer(current: current, candidate: candidate, updatedAt: \.updatedAt, createdAt: \.createdAt)
    }

    private static func mergeLocalRuntimeModelAsset(_ winner: LocalRuntimeModelAsset, from loser: LocalRuntimeModelAsset) {
        if winner.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           loser.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            winner.displayName = loser.displayName
        }
        if normalizedIdentifierKey(winner.runtimeModelIdentifier) == nil,
           loser.runtimeModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            winner.runtimeModelIdentifier = loser.runtimeModelIdentifier
        }
        if normalizedPathKey(winner.localFilePath) == nil,
           let loserPath = loser.localFilePath?.trimmingCharacters(in: .whitespacesAndNewlines),
           loserPath.isEmpty == false {
            winner.localFilePath = loserPath
        }
        if winner.downloadURL == nil, let loserURL = loser.downloadURL {
            winner.downloadURL = loserURL
        }
        if winner.sourceLabel == nil, let loserSourceLabel = loser.sourceLabel {
            winner.sourceLabel = loserSourceLabel
        }
        if winner.detailsText == nil, let loserDetailsText = loser.detailsText {
            winner.detailsText = loserDetailsText
        }
        if winner.downloadError == nil, let loserDownloadError = loser.downloadError {
            winner.downloadError = loserDownloadError
        }
        if winner.sizeBytes == nil, let loserSizeBytes = loser.sizeBytes {
            winner.sizeBytes = loserSizeBytes
        }
        if winner.expectedSizeBytes == nil, let loserExpectedSizeBytes = loser.expectedSizeBytes {
            winner.expectedSizeBytes = loserExpectedSizeBytes
        }
        if loser.downloadedBytes > winner.downloadedBytes {
            winner.downloadedBytes = loser.downloadedBytes
        }
        if loser.downloadProgress > winner.downloadProgress {
            winner.downloadProgress = loser.downloadProgress
        }
        if preferenceScore(for: loser.installState) > preferenceScore(for: winner.installState) {
            winner.installState = loser.installState
        }
        winner.updatedAt = max(winner.updatedAt, loser.updatedAt)
        winner.createdAt = min(winner.createdAt, loser.createdAt)
    }

    private static func localRuntimeModelPreferenceScore(_ model: LocalRuntimeModelAsset) -> Int {
        var score = preferenceScore(for: model.installState)
        score += normalizedPathKey(model.localFilePath) == nil ? 0 : 4
        score += normalizedIdentifierKey(model.runtimeModelIdentifier) == nil ? 0 : 2
        score += preferenceScore(forOptionalString: model.downloadURL)
        score += preferenceScore(forOptionalString: model.detailsText)
        return score
    }

    private static func preferenceScore(for state: LocalRuntimeInstallState) -> Int {
        switch state {
        case .installed:
            5
        case .downloading:
            4
        case .paused:
            3
        case .available:
            2
        case .failed:
            1
        }
    }

    private static func preferenceScore(for status: ToolCallStatus) -> Int {
        switch status {
        case .completed:
            3
        case .failed:
            2
        case .running:
            1
        }
    }

    private static func preferenceScore(forOptionalString value: String?) -> Int {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              trimmed.isEmpty == false else {
            return 0
        }
        return 1
    }

    private static func preferenceScore(forOptionalData value: Data?) -> Int {
        guard let value, value.isEmpty == false else {
            return 0
        }
        return 1
    }

    private static func normalizedPathKey(_ path: String?) -> String? {
        guard let trimmed = path?.trimmingCharacters(in: .whitespacesAndNewlines),
              trimmed.isEmpty == false else {
            return nil
        }
        return trimmed.lowercased()
    }

    private static func normalizedIdentifierKey(_ identifier: String) -> String? {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else {
            return nil
        }
        return trimmed.lowercased()
    }
}
