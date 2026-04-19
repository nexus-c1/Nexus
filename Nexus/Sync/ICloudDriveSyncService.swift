import Foundation
import Combine
import SwiftData

@MainActor
final class ICloudDriveSyncService: ObservableObject {
    @Published private(set) var isAvailable = false
    @Published private(set) var rootDirectoryURL: URL?
    @Published private(set) var lastErrorMessage: String?
    @Published private(set) var isSynchronizing = false
    @Published private(set) var syncProgress: Double = 0
    @Published private(set) var syncStatusText: String?

    private let modelContainer: ModelContainer
    private let continuitySettingsStore: ContinuitySettingsStore
    private var syncTask: Task<Void, Never>?
    private var lastProgressUpdateDate: Date = .distantPast
    private var lastProgressPhase: DriveSyncProgress.Phase?

    init(
        modelContainer: ModelContainer,
        continuitySettingsStore: ContinuitySettingsStore
    ) {
        self.modelContainer = modelContainer
        self.continuitySettingsStore = continuitySettingsStore
    }

    deinit {
        syncTask?.cancel()
    }

    func start() {
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            guard let self else {
                return
            }

            while Task.isCancelled == false {
                await self.synchronizeOnce()
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    func synchronizeNow() {
        Task { @MainActor in
            await synchronizeOnce()
        }
    }

    private func synchronizeOnce() async {
        guard continuitySettingsStore.iCloudStorageEnabled else {
            isAvailable = false
            rootDirectoryURL = nil
            lastErrorMessage = nil
            return
        }

        guard isSynchronizing == false else {
            return
        }

        isSynchronizing = true
        lastProgressUpdateDate = .distantPast
        lastProgressPhase = nil
        updateProgress(
            DriveSyncProgress(phase: .preparing, completedUnitCount: 0, totalUnitCount: 1)
        )
        defer {
            isSynchronizing = false
            lastProgressPhase = nil
            syncProgress = 0
            syncStatusText = nil
        }

        do {
            let localConfiguration = try makeLocalConfigurationSnapshot()
            let result = try await ICloudDriveSyncTransport.perform(
                modelContainer: modelContainer,
                localConfiguration: localConfiguration,
                progress: { [weak self] progress in
                    await self?.updateProgress(progress)
                }
            )

            rootDirectoryURL = result.rootDirectoryURL
            isAvailable = true
            lastErrorMessage = nil

            if let remoteConfiguration = result.remoteConfiguration {
                updateProgress(
                    DriveSyncProgress(phase: .syncingConfiguration, completedUnitCount: 1, totalUnitCount: 1)
                )
                try applyRemoteConfiguration(remoteConfiguration)
            }
            updateProgress(
                DriveSyncProgress(phase: .finalizing, completedUnitCount: 1, totalUnitCount: 1)
            )
#if os(iOS) && canImport(WatchConnectivity) && !targetEnvironment(macCatalyst)
            WatchCompanionSyncService.shared.pushSettingsIfNeeded()
#endif
        } catch {
            isAvailable = false
            rootDirectoryURL = nil
            lastErrorMessage = error.localizedDescription
        }
    }

    private func updateProgress(_ progress: DriveSyncProgress) {
        let now = Date()
        let phaseChanged = progress.phase != lastProgressPhase
        guard phaseChanged || now.timeIntervalSince(lastProgressUpdateDate) >= 0.1 else {
            return
        }
        lastProgressUpdateDate = now
        lastProgressPhase = progress.phase
        let phaseRange = progress.phase.progressRange
        syncProgress = phaseRange.lowerBound + (phaseRange.upperBound - phaseRange.lowerBound) * progress.fractionComplete
        syncStatusText = progress.phase.statusText
    }

    private func makeLocalConfigurationSnapshot() throws -> DriveConfiguration {
        let context = ModelContext(modelContainer)
        let settings = try ModelServiceSettingsRepository(modelContext: context).loadOrCreateSettings()

        return DriveConfiguration(
            generatedAt: max(settings.updatedAt, continuitySettingsStore.configurationUpdatedAt),
            continuity: .init(
                handoffEnabled: continuitySettingsStore.handoffEnabled,
                nearbyDiscoveryEnabled: continuitySettingsStore.nearbyDiscoveryEnabled,
                iCloudStorageEnabled: continuitySettingsStore.iCloudStorageEnabled
            ),
            modelSettings: .init(settings)
        )
    }

    private func applyRemoteConfiguration(_ remoteConfiguration: DriveConfiguration) throws {
        let context = ModelContext(modelContainer)
        let settings = try ModelServiceSettingsRepository(modelContext: context).loadOrCreateSettings()
        let localGeneratedAt = max(settings.updatedAt, continuitySettingsStore.configurationUpdatedAt)
        guard remoteConfiguration.generatedAt > localGeneratedAt else {
            return
        }

        let currentContinuity = ContinuityConfiguration(
            handoffEnabled: continuitySettingsStore.handoffEnabled,
            nearbyDiscoveryEnabled: continuitySettingsStore.nearbyDiscoveryEnabled,
            iCloudStorageEnabled: continuitySettingsStore.iCloudStorageEnabled
        )
        if remoteConfiguration.continuity != currentContinuity {
            continuitySettingsStore.applyDriveConfiguration(
                handoffEnabled: remoteConfiguration.continuity.handoffEnabled,
                nearbyDiscoveryEnabled: remoteConfiguration.continuity.nearbyDiscoveryEnabled,
                iCloudStorageEnabled: remoteConfiguration.continuity.iCloudStorageEnabled,
                updatedAt: remoteConfiguration.generatedAt
            )
        }

        let currentModelSettings = ModelSettingsConfiguration(settings)
        guard remoteConfiguration.modelSettings != currentModelSettings else {
            return
        }

        remoteConfiguration.modelSettings.apply(to: settings)
        settings.updatedAt = remoteConfiguration.generatedAt
        try context.save()
    }
}

private extension DriveSyncProgress.Phase {
    var progressRange: ClosedRange<Double> {
        switch self {
        case .preparing:
            0.02...0.08
        case .resolvingContainer:
            0.08...0.14
        case .applyingDeletions:
            0.14...0.28
        case .scanningChats:
            0.28...0.42
        case .applyingRemoteChats:
            0.42...0.66
        case .publishingLocalChats:
            0.66...0.86
        case .syncingConfiguration:
            0.86...0.96
        case .finalizing:
            0.96...1.0
        }
    }

    var statusText: String {
        switch self {
        case .preparing:
            AppLocalization.string("Preparing Sync", default: "Preparing Sync")
        case .resolvingContainer:
            AppLocalization.string("Finding iCloud Container", default: "Finding iCloud Container")
        case .scanningChats:
            AppLocalization.string("Scanning iCloud Chats", default: "Scanning iCloud Chats")
        case .applyingDeletions:
            AppLocalization.string("Reconciling Deleted Chats", default: "Reconciling Deleted Chats")
        case .applyingRemoteChats:
            AppLocalization.string("Downloading iCloud Updates", default: "Downloading iCloud Updates")
        case .publishingLocalChats:
            AppLocalization.string("Publishing Local Updates", default: "Publishing Local Updates")
        case .syncingConfiguration:
            AppLocalization.string("Syncing Configuration", default: "Syncing Configuration")
        case .finalizing:
            AppLocalization.string("Finishing Sync", default: "Finishing Sync")
        }
    }
}
