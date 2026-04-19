import Foundation
import Combine
import SwiftData

@MainActor
final class ContinuitySettingsStore: ObservableObject {
    private enum Keys {
        static let handoffEnabled = "continuity.handoffEnabled"
        static let nearbyDiscoveryEnabled = "continuity.nearbyDiscoveryEnabled"
        static let iCloudStorageEnabled = "continuity.iCloudStorageEnabled"
        static let configurationUpdatedAt = "continuity.configurationUpdatedAt"
        static let migrationVersion = "continuity.cloudMigrationVersion"
        static let migrationDate = "continuity.cloudMigrationDate"
    }

    private static let currentMigrationVersion = 1

    @Published var handoffEnabled: Bool
    @Published var nearbyDiscoveryEnabled: Bool
    @Published var iCloudStorageEnabled: Bool
    @Published private(set) var configurationUpdatedAt: Date
    @Published private(set) var migrationCompletedAt: Date?
    @Published private(set) var migrationErrorMessage: String?
    @Published private(set) var isMigrationInProgress = false
    @Published private(set) var isKeyValueSyncActive = false
    @Published private(set) var lastKeyValueSyncErrorMessage: String?

    let runtimeICloudStatus: ICloudRuntimeStatus

    var runtimeCloudKitEnabled: Bool {
        runtimeICloudStatus.isCloudKitRuntimeEnabled
    }

    private let defaults: UserDefaults
    private let modelContainer: ModelContainer
    private let ubiquitousStore: NSUbiquitousKeyValueStore
    private var ubiquitousStoreObserver: NSObjectProtocol?
    private var isApplyingExternalKeyValueChange = false

    init(
        modelContainer: ModelContainer,
        defaults: UserDefaults = .standard,
        runtimeICloudStatus: ICloudRuntimeStatus,
        ubiquitousStore: NSUbiquitousKeyValueStore = .default
    ) {
        self.defaults = defaults
        self.modelContainer = modelContainer
        self.runtimeICloudStatus = runtimeICloudStatus
        self.ubiquitousStore = ubiquitousStore
        self.handoffEnabled = defaults.object(forKey: Keys.handoffEnabled) as? Bool ?? true
        self.nearbyDiscoveryEnabled = defaults.object(forKey: Keys.nearbyDiscoveryEnabled) as? Bool ?? false
        self.iCloudStorageEnabled = defaults.object(forKey: Keys.iCloudStorageEnabled) as? Bool ?? true
        self.configurationUpdatedAt = defaults.object(forKey: Keys.configurationUpdatedAt) as? Date ?? .distantPast
        self.migrationCompletedAt = defaults.object(forKey: Keys.migrationDate) as? Date
        self.migrationErrorMessage = nil
        self.isKeyValueSyncActive = false
        self.lastKeyValueSyncErrorMessage = nil
        configureKeyValueStoreSyncIfNeeded()
    }

    deinit {
        if let ubiquitousStoreObserver {
            NotificationCenter.default.removeObserver(ubiquitousStoreObserver)
        }
    }

    var requiresRestartForCloudPreferenceChange: Bool {
        runtimeCloudKitEnabled != iCloudStorageEnabled
    }

    func setHandoffEnabled(_ isEnabled: Bool) {
        guard handoffEnabled != isEnabled else {
            return
        }
        handoffEnabled = isEnabled
        defaults.set(isEnabled, forKey: Keys.handoffEnabled)
        touchConfigurationUpdatedAt(.now)
        pushCurrentStateToKeyValueStoreIfNeeded()
    }

    func setNearbyDiscoveryEnabled(_ isEnabled: Bool) {
        guard nearbyDiscoveryEnabled != isEnabled else {
            return
        }
        nearbyDiscoveryEnabled = isEnabled
        defaults.set(isEnabled, forKey: Keys.nearbyDiscoveryEnabled)
        touchConfigurationUpdatedAt(.now)
        pushCurrentStateToKeyValueStoreIfNeeded()
    }

    func setICloudStorageEnabled(_ isEnabled: Bool) {
        guard iCloudStorageEnabled != isEnabled else {
            return
        }
        iCloudStorageEnabled = isEnabled
        defaults.set(isEnabled, forKey: Keys.iCloudStorageEnabled)
        touchConfigurationUpdatedAt(.now)
        if isEnabled {
            synchronizeKeyValueStore()
        }
        pushCurrentStateToKeyValueStoreIfNeeded()
        if isEnabled && runtimeCloudKitEnabled {
            scheduleLegacyChatsPreparation()
        }
    }

    func applyDriveConfiguration(
        handoffEnabled: Bool,
        nearbyDiscoveryEnabled: Bool,
        iCloudStorageEnabled: Bool,
        updatedAt: Date
    ) {
        let stateChanged = handoffEnabled != self.handoffEnabled
            || nearbyDiscoveryEnabled != self.nearbyDiscoveryEnabled
            || iCloudStorageEnabled != self.iCloudStorageEnabled
        guard stateChanged || updatedAt > configurationUpdatedAt else {
            return
        }
        self.handoffEnabled = handoffEnabled
        self.nearbyDiscoveryEnabled = nearbyDiscoveryEnabled
        self.iCloudStorageEnabled = iCloudStorageEnabled
        defaults.set(handoffEnabled, forKey: Keys.handoffEnabled)
        defaults.set(nearbyDiscoveryEnabled, forKey: Keys.nearbyDiscoveryEnabled)
        defaults.set(iCloudStorageEnabled, forKey: Keys.iCloudStorageEnabled)
        touchConfigurationUpdatedAt(updatedAt)
        pushCurrentStateToKeyValueStoreIfNeeded()
    }

    func scheduleLegacyChatsPreparation(force: Bool = false) {
        guard runtimeCloudKitEnabled, iCloudStorageEnabled else {
            return
        }

        let currentVersion = defaults.integer(forKey: Keys.migrationVersion)
        guard force || currentVersion < Self.currentMigrationVersion else {
            migrationCompletedAt = defaults.object(forKey: Keys.migrationDate) as? Date
            return
        }

        let now = Date()
        isMigrationInProgress = true
        migrationErrorMessage = nil

        let defaults = self.defaults

        Task { @MainActor in
            do {
                let context = ModelContext(self.modelContainer)
                try Self.touchForCloudExport(context: context, at: now)

                defaults.set(Self.currentMigrationVersion, forKey: Keys.migrationVersion)
                defaults.set(now, forKey: Keys.migrationDate)
                self.migrationCompletedAt = now
                self.migrationErrorMessage = nil
                self.isMigrationInProgress = false
            } catch {
                self.migrationErrorMessage = error.localizedDescription
                self.isMigrationInProgress = false
            }
        }
    }

    nonisolated private static func touchForCloudExport(context: ModelContext, at date: Date) throws {
        let conversations = try context.fetch(FetchDescriptor<Conversation>())
        for conversation in conversations {
            conversation.updatedAt = max(conversation.updatedAt, date)
        }

        let branches = try context.fetch(FetchDescriptor<Branch>())
        for branch in branches {
            branch.updatedAt = max(branch.updatedAt, date)
        }

        let turns = try context.fetch(FetchDescriptor<Turn>())
        for turn in turns {
            turn.updatedAt = max(turn.updatedAt, date)
        }

        let generationRuns = try context.fetch(FetchDescriptor<GenerationRun>())
        for run in generationRuns where run.endedAt != nil {
            run.endedAt = max(run.endedAt ?? date, date)
        }

        let devicePeerStates = try context.fetch(FetchDescriptor<DevicePeerState>())
        for peerState in devicePeerStates {
            peerState.lastSeenAt = max(peerState.lastSeenAt, date)
        }

        let modelSettings = try context.fetch(FetchDescriptor<ModelServiceSettings>())
        for settings in modelSettings {
            settings.updatedAt = max(settings.updatedAt, date)
        }

        try context.save()
    }

    private func touchConfigurationUpdatedAt(_ date: Date) {
        configurationUpdatedAt = date
        defaults.set(date, forKey: Keys.configurationUpdatedAt)
    }

    private func configureKeyValueStoreSyncIfNeeded() {
        guard runtimeICloudStatus.isKeyValueStoreConfigured else {
            return
        }

        ubiquitousStoreObserver = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: ubiquitousStore,
            queue: .main
        ) { [weak self] notification in
            guard let self else {
                return
            }
            MainActor.assumeIsolated {
                self.handleExternalKeyValueStoreChange(notification)
            }
        }

        synchronizeKeyValueStore()
        pullStateFromKeyValueStoreIfNewer()
        pushCurrentStateToKeyValueStoreIfNeeded()
    }

    private func synchronizeKeyValueStore() {
        guard runtimeICloudStatus.isKeyValueStoreConfigured else {
            isKeyValueSyncActive = false
            return
        }

        let didSynchronize = ubiquitousStore.synchronize()
        isKeyValueSyncActive = didSynchronize
        if didSynchronize == false {
            lastKeyValueSyncErrorMessage = "Nexus could not reach iCloud key-value storage for this account."
        } else {
            lastKeyValueSyncErrorMessage = nil
        }
    }

    private func handleExternalKeyValueStoreChange(_ notification: Notification) {
        synchronizeKeyValueStore()
        guard iCloudStorageEnabled else {
            return
        }
        pullStateFromKeyValueStoreIfNewer()
    }

    private func pullStateFromKeyValueStoreIfNewer() {
        guard runtimeICloudStatus.isKeyValueStoreConfigured else {
            return
        }

        let remoteTimestamp = ubiquitousStore.double(forKey: Keys.configurationUpdatedAt)
        guard remoteTimestamp > 0 else {
            return
        }

        let remoteUpdatedAt = Date(timeIntervalSince1970: remoteTimestamp)
        guard remoteUpdatedAt > configurationUpdatedAt else {
            return
        }

        isApplyingExternalKeyValueChange = true
        defer { isApplyingExternalKeyValueChange = false }

        handoffEnabled = ubiquitousStore.object(forKey: Keys.handoffEnabled) as? Bool ?? handoffEnabled
        nearbyDiscoveryEnabled = ubiquitousStore.object(forKey: Keys.nearbyDiscoveryEnabled) as? Bool ?? nearbyDiscoveryEnabled
        iCloudStorageEnabled = ubiquitousStore.object(forKey: Keys.iCloudStorageEnabled) as? Bool ?? iCloudStorageEnabled

        defaults.set(handoffEnabled, forKey: Keys.handoffEnabled)
        defaults.set(nearbyDiscoveryEnabled, forKey: Keys.nearbyDiscoveryEnabled)
        defaults.set(iCloudStorageEnabled, forKey: Keys.iCloudStorageEnabled)
        touchConfigurationUpdatedAt(remoteUpdatedAt)
    }

    private func pushCurrentStateToKeyValueStoreIfNeeded() {
        guard runtimeICloudStatus.isKeyValueStoreConfigured, iCloudStorageEnabled, isApplyingExternalKeyValueChange == false else {
            return
        }

        ubiquitousStore.set(handoffEnabled, forKey: Keys.handoffEnabled)
        ubiquitousStore.set(nearbyDiscoveryEnabled, forKey: Keys.nearbyDiscoveryEnabled)
        ubiquitousStore.set(iCloudStorageEnabled, forKey: Keys.iCloudStorageEnabled)
        ubiquitousStore.set(configurationUpdatedAt.timeIntervalSince1970, forKey: Keys.configurationUpdatedAt)
        synchronizeKeyValueStore()
    }
}
