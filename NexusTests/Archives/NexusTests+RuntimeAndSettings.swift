import Foundation
import SwiftData
import Testing
@testable import Nexus

@MainActor
extension NexusTests {
    @Test func modelServiceSupportsConfiguredSourceFamilies() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let service = UniversalAIModelService(modelContext: context)

        #expect(service.supportedSources() == [
            .foundationModels,
            .onDeviceModels,
            .localModelServer,
            .openAICompatibleHTTP,
        ])

        let settings = try ModelServiceSettingsRepository(modelContext: context).loadOrCreateSettings()
        settings.activeSource = .openAICompatibleHTTP
        settings.openAIAPIKey = "test-key"
        try context.save()

        let descriptor = try service.activeProviderDescriptor()
        #expect(descriptor.source == .openAICompatibleHTTP)
        #expect(descriptor.modelIdentifier == settings.openAIModelIdentifier)
        #expect(descriptor.baseURL == settings.openAIBaseURL)
    }

    @Test func visibleDriveConfigurationMirrorRedactsOpenAIAPIKey() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let settings = try ModelServiceSettingsRepository(modelContext: context).loadOrCreateSettings()
        settings.openAIAPIKey = "sk-test-secret"
        let configuration = DriveConfiguration(
            generatedAt: .now,
            continuity: .init(
                handoffEnabled: true,
                nearbyDiscoveryEnabled: true,
                iCloudStorageEnabled: true
            ),
            modelSettings: .init(settings)
        )

        let redacted = configuration.redactedForVisibleMirror()

        #expect(configuration.modelSettings.openAIAPIKey == "sk-test-secret")
        #expect(redacted.modelSettings.openAIAPIKey == "")
    }

    @Test func openAICompatibleEndpointResolverNormalizesProviderRoots() {
        #expect(
            OpenAICompatibleEndpointResolver.modelsURL(baseURL: "https://api.deepseek.com/v1/")?.absoluteString ==
            "https://api.deepseek.com/v1/models"
        )
        #expect(
            OpenAICompatibleEndpointResolver.chatCompletionsURL(baseURL: "https://api.deepseek.com/v1/")?.absoluteString ==
            "https://api.deepseek.com/v1/chat/completions"
        )
    }

    @Test func openAICompatibleEndpointResolverAcceptsFullEndpointInputs() {
        #expect(
            OpenAICompatibleEndpointResolver.modelsURL(baseURL: "https://api.deepseek.com/v1/chat/completions")?.absoluteString ==
            "https://api.deepseek.com/v1/models"
        )
        #expect(
            OpenAICompatibleEndpointResolver.chatCompletionsURL(baseURL: "https://api.deepseek.com/v1/models")?.absoluteString ==
            "https://api.deepseek.com/v1/chat/completions"
        )
    }

    @Test func clearAllDataRemovesLocalRuntimeRecords() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let suiteName = "AppResetServiceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        let continuitySettingsStore = ContinuitySettingsStore(
            modelContainer: container,
            defaults: defaults,
            runtimeICloudStatus: ICloudRuntimeStatus(
                containerIdentifier: nil,
                isCapabilityConfigured: false,
                userRequestedSyncAtLaunch: false,
                isCloudKitRuntimeEnabled: false,
                storageMode: .inMemory,
                launchErrorMessage: nil
            )
        )
        let setupStateStore = AppSetupStateStore(defaults: defaults)

        context.insert(
            LocalRuntimeProviderSource(
                name: "Test Source",
                baseURL: "http://localhost:11434"
            )
        )
        context.insert(
            LocalRuntimeModelAsset(
                displayName: "Test Model",
                runtimeModelIdentifier: "llama-test",
                origin: .manualDownload,
                installState: .installed
            )
        )
        try context.save()

        try AppResetService.clearAllData(
            modelContext: context,
            continuitySettingsStore: continuitySettingsStore,
            setupStateStore: setupStateStore,
            defaults: defaults
        )

        #expect(try context.fetch(FetchDescriptor<LocalRuntimeProviderSource>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<LocalRuntimeModelAsset>()).isEmpty)
    }

    @Test func thinkingPlaceholderDetectionIsLocaleIndependent() {
        let spanishPlaceholder = AppLocalization.string(
            "Thinking...",
            default: "Thinking...",
            language: .spanish
        )

        #expect(AppLocalization.isThinkingPlaceholderText(AppLocalization.thinkingPlaceholderToken))
        #expect(AppLocalization.isThinkingPlaceholderText(spanishPlaceholder))
        #expect(AppLocalization.isThinkingPlaceholderText("Actual response") == false)
    }

    @Test func thinkingStoppedDetectionIsLocaleIndependent() {
        let frenchStopped = AppLocalization.string(
            "Thinking stopped.",
            default: "Thinking stopped.",
            language: .french
        )

        #expect(AppLocalization.isThinkingStoppedText(AppLocalization.thinkingStoppedToken))
        #expect(AppLocalization.isThinkingStoppedText(frenchStopped))
        #expect(AppLocalization.isThinkingStoppedText("Thinking...") == false)
    }

    @Test func activityContinuationFallsBackForBlankTitlesAndRoundTripsRoute() {
        let route = ConversationRoute(
            conversationID: UUID(),
            branchID: UUID(),
            turnID: UUID(),
            scrollAnchor: nil
        )
        let activity = NSUserActivity(activityType: ActivityContinuationKey.activityType)

        SwiftDataActivityContinuationService.configure(activity: activity, using: route, title: "   ")

        #expect(activity.title == "Continue Conversation")
        let restoredRoute = SwiftDataActivityContinuationService.route(from: activity)
        #expect(restoredRoute == route)
    }

    @Test func openAIEndpointResolverRejectsRelativeAndUnsupportedBaseURLs() {
        #expect(OpenAICompatibleEndpointResolver.modelsURL(baseURL: "api.openai.com/v1") == nil)
        #expect(OpenAICompatibleEndpointResolver.modelsURL(baseURL: "ftp://api.openai.com/v1") == nil)
        #expect(OpenAICompatibleEndpointResolver.chatCompletionsURL(baseURL: "file:///tmp/provider") == nil)
    }

    @Test func openAIEndpointResolverNormalizesExistingEndpoints() {
        #expect(
            OpenAICompatibleEndpointResolver.modelsURL(
                baseURL: "https://api.openai.com/v1/chat/completions?unused=1#fragment"
            )?.absoluteString == "https://api.openai.com/v1/models"
        )
        #expect(
            OpenAICompatibleEndpointResolver.chatCompletionsURL(
                baseURL: "https://api.openai.com/v1/models"
            )?.absoluteString == "https://api.openai.com/v1/chat/completions"
        )
    }

    @Test func attachmentAutoReadSettingsDefaultOCRLanguagePriorityIsStable() {
        #expect(AttachmentAutoReadSettings.defaultOCRLanguagePriority == ["en-US", "zh-Hans"])
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        #expect(AttachmentAutoReadSettings.preferredOCRLanguages(userDefaults: defaults) == ["en-US", "zh-Hans"])
    }

    @Test func attachmentAutoReadSettingsNormalizeAndDeduplicateOCRLanguagePriority() {
        let parsed = AttachmentAutoReadSettings.parseLanguagePriorityList(" en-US, zh-Hans ; en-US\nja-JP ")
        #expect(parsed == ["en-US", "zh-Hans", "ja-JP"])
        #expect(
            AttachmentAutoReadSettings.normalizedOCRLanguagePriorityString(" en-US, zh-Hans ; en-US\nja-JP ")
            == "en-US, zh-Hans, ja-JP"
        )
    }
}
