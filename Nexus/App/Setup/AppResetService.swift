import Foundation
import SwiftData

@MainActor
enum AppResetService {
    static func clearAllData(
        modelContext: ModelContext,
        continuitySettingsStore: ContinuitySettingsStore,
        setupStateStore: AppSetupStateStore,
        defaults: UserDefaults = .standard
    ) throws {
        try deleteAllModels(in: modelContext)
        try modelContext.save()

        if let bundleIdentifier = Bundle.main.bundleIdentifier {
            defaults.removePersistentDomain(forName: bundleIdentifier)
        }

        continuitySettingsStore.applyDriveConfiguration(
            handoffEnabled: true,
            nearbyDiscoveryEnabled: false,
            iCloudStorageEnabled: true,
            updatedAt: .now
        )
        setupStateStore.reloadFromDefaults()

        _ = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        try modelContext.save()
    }

    private static func deleteAllModels(in modelContext: ModelContext) throws {
        try deleteAll(Conversation.self, in: modelContext)
        try deleteAll(Branch.self, in: modelContext)
        try deleteAll(Turn.self, in: modelContext)
        try deleteAll(MessagePart.self, in: modelContext)
        try deleteAll(GenerationRun.self, in: modelContext)
        try deleteAll(ToolCall.self, in: modelContext)
        try deleteAll(ToolResult.self, in: modelContext)
        try deleteAll(AuditHistoryEntry.self, in: modelContext)
        try deleteAll(SummaryCheckpoint.self, in: modelContext)
        try deleteAll(ActivitySnapshot.self, in: modelContext)
        try deleteAll(MergeRecord.self, in: modelContext)
        try deleteAll(DevicePeerState.self, in: modelContext)
        try deleteAll(ModelServiceSettings.self, in: modelContext)
        try deleteAll(LocalRuntimeProviderSource.self, in: modelContext)
        try deleteAll(LocalRuntimeModelAsset.self, in: modelContext)
        try deleteAll(WorkshopPromptPackage.self, in: modelContext)
        try deleteAll(WorkshopSkillPackage.self, in: modelContext)
    }

    private static func deleteAll<ModelType: PersistentModel>(
        _ type: ModelType.Type,
        in modelContext: ModelContext
    ) throws {
        let items = try modelContext.fetch(FetchDescriptor<ModelType>())
        for item in items {
            modelContext.delete(item)
        }
    }
}
