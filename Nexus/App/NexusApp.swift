import SwiftUI
import SwiftData
import Combine
#if os(iOS) && !targetEnvironment(macCatalyst)
import AppIntents
#endif
#if os(iOS) && canImport(WatchConnectivity) && !targetEnvironment(macCatalyst)
import WatchConnectivity
#endif
#if os(macOS)
import AppKit
#endif

@main
struct NexusApp: App {
    @AppStorage(AppLanguage.storageKey) private var selectedAppLanguageCode = AppLanguage.system.rawValue
#if os(iOS) && !targetEnvironment(macCatalyst)
    @UIApplicationDelegateAdaptor(LocalRuntimeApplicationDelegate.self) private var localRuntimeApplicationDelegate
#endif
    @StateObject private var chatTransferController = ChatTransferController()
    @StateObject private var appSetupStateStore = AppSetupStateStore()
    @StateObject private var appIntentRoutingController = NexusAppIntentRoutingController()
    @StateObject private var conversationCommandController = ConversationCommandController()
    @StateObject private var conversationSessionController: ConversationSessionController
    @StateObject private var continuitySettingsStore: ContinuitySettingsStore
    @StateObject private var nearbyLiveStateService: NearbyLiveStateService
    @StateObject private var iCloudDriveSyncService: ICloudDriveSyncService
    @StateObject private var shellCommandApprovalStore = ShellCommandApprovalStore()
    @StateObject private var continuedProcessingTaskController: ContinuedProcessingTaskController
    @StateObject private var localRuntimeResidencyController = OnDeviceModelResidencyController.shared
    @StateObject private var documentOpenController = DocumentOpenController()
    @StateObject private var windowAttachmentDropController = WindowAttachmentDropController()
#if os(macOS)
#endif
    @State private var currentHandoffActivity: NSUserActivity?

    init() {
        EmbeddedLinuxRuntimeHost.runIfNeeded()
        let modelContainer = PersistenceController.sharedModelContainer
        _ = LocalRuntimeDownloadTaskController.shared
        LocalRuntimeBackgroundDownloadService.shared.bootstrapIfNeeded()
        let continuitySettingsStore = ContinuitySettingsStore(
            modelContainer: modelContainer,
            runtimeICloudStatus: PersistenceController.runtimeStatus
        )
        _conversationSessionController = StateObject(wrappedValue: ConversationSessionController())
        _continuitySettingsStore = StateObject(wrappedValue: continuitySettingsStore)
        _nearbyLiveStateService = StateObject(
            wrappedValue: NearbyLiveStateService(
                modelContainer: modelContainer,
                continuitySettingsStore: continuitySettingsStore
            )
        )
        _iCloudDriveSyncService = StateObject(
            wrappedValue: ICloudDriveSyncService(
                modelContainer: modelContainer,
                continuitySettingsStore: continuitySettingsStore
            )
        )
        _continuedProcessingTaskController = StateObject(wrappedValue: ContinuedProcessingTaskController())
    }

    private var appLanguage: AppLanguage {
        AppLanguage(rawValue: selectedAppLanguageCode) ?? .system
    }

    private var handoffRouteSignature: String {
        guard continuitySettingsStore.handoffEnabled,
              let route = conversationSessionController.currentRoute else {
            return "disabled"
        }

        return [
            route.conversationID.uuidString,
            route.branchID.uuidString,
            route.turnID?.uuidString ?? "nil",
            route.scrollAnchor ?? "",
            chatTransferController.currentConversationTitle ?? ""
        ].joined(separator: "#")
    }

    @ViewBuilder
    private var rootContentView: some View {
        ContentView()
            .modifier(SharedAppEnvironmentModifier(
                chatTransferController: chatTransferController,
                appSetupStateStore: appSetupStateStore,
                appIntentRoutingController: appIntentRoutingController,
                conversationCommandController: conversationCommandController,
                conversationSessionController: conversationSessionController,
                continuitySettingsStore: continuitySettingsStore,
                nearbyLiveStateService: nearbyLiveStateService,
                iCloudDriveSyncService: iCloudDriveSyncService,
                shellCommandApprovalStore: shellCommandApprovalStore,
                continuedProcessingTaskController: continuedProcessingTaskController,
                localRuntimeResidencyController: localRuntimeResidencyController,
                locale: appLanguage.locale
            ))
            .environmentObject(documentOpenController)
            .environmentObject(windowAttachmentDropController)
            .onContinueUserActivity(ActivityContinuationKey.activityType) { activity in
                conversationSessionController.handleIncomingRoute(
                    SwiftDataActivityContinuationService.route(from: activity)
                )
            }
            .onAppear {
                updateHandoffActivity()
            }
            .onChange(of: handoffRouteSignature) { _, _ in
                updateHandoffActivity()
            }
            .task {
                PersistentStoreRepairService.repairIfNeeded(modelContext: PersistenceController.sharedModelContainer.mainContext)
                try? AuditHistoryStore(modelContext: PersistenceController.sharedModelContainer.mainContext)
                    .markRunningEntriesAsFailed()
                NexusSpotlightIndexer.indexCurrentContent()
                continuitySettingsStore.scheduleLegacyChatsPreparation()
#if os(iOS) && canImport(WatchConnectivity) && !targetEnvironment(macCatalyst)
                WatchCompanionSyncService.shared.start(modelContainer: PersistenceController.sharedModelContainer)
#endif
                iCloudDriveSyncService.start()
            }
    }

    @ViewBuilder
    private var oobeContentView: some View {
        OOBEFlowView()
            .modifier(SharedAppEnvironmentModifier(
                chatTransferController: chatTransferController,
                appSetupStateStore: appSetupStateStore,
                appIntentRoutingController: appIntentRoutingController,
                conversationCommandController: conversationCommandController,
                conversationSessionController: conversationSessionController,
                continuitySettingsStore: continuitySettingsStore,
                nearbyLiveStateService: nearbyLiveStateService,
                iCloudDriveSyncService: iCloudDriveSyncService,
                shellCommandApprovalStore: shellCommandApprovalStore,
                continuedProcessingTaskController: continuedProcessingTaskController,
                localRuntimeResidencyController: localRuntimeResidencyController,
                locale: appLanguage.locale
            ))
            .environmentObject(documentOpenController)
            .environmentObject(windowAttachmentDropController)
    }

    @ViewBuilder
    private var macOSRootWindowContent: some View {
        if appSetupStateStore.isCompleted {
            rootContentView
        } else {
            oobeContentView
        }
    }

    private func updateHandoffActivity() {
        guard continuitySettingsStore.handoffEnabled,
              let route = conversationSessionController.currentRoute else {
            currentHandoffActivity?.invalidate()
            currentHandoffActivity = nil
            return
        }

        let activity = currentHandoffActivity ?? NSUserActivity(activityType: ActivityContinuationKey.activityType)
        SwiftDataActivityContinuationService.configure(
            activity: activity,
            using: route,
            title: chatTransferController.currentConversationTitle
        )
        activity.needsSave = true
        activity.becomeCurrent()
        currentHandoffActivity = activity
    }

    var body: some Scene {
#if os(macOS)
        Window("Nexus", id: "main") {
            macOSRootWindowContent
                .onOpenURL { url in
                    documentOpenController.queue(url)
                }
        }
        .modelContainer(PersistenceController.sharedModelContainer)
        .commands {
            AboutMenuCommands()
            ChatTransferCommands(controller: chatTransferController)
            ConversationCommands(controller: conversationCommandController)
        }
        .defaultSize(width: 920, height: 760)
#else
        WindowGroup {
            SetupCompletionTransitionHost(
                isCompleted: appSetupStateStore.isCompleted,
                mainContent: { rootContentView },
                setupContent: { oobeContentView }
            )
#if os(iOS) && !targetEnvironment(macCatalyst)
            .onAppIntentExecution(OpenNexusConversationIntent.self) { intent in
                appIntentRoutingController.enqueue(
                    .openConversation(id: intent.target.id, initialMessage: intent.initialMessage)
                )
            }
            .onAppIntentExecution(OpenNexusProjectIntent.self) { intent in
                appIntentRoutingController.enqueue(.openProject(id: intent.target.id))
            }
#endif
            .onOpenURL { url in
                documentOpenController.queue(url)
            }
        }
        .modelContainer(PersistenceController.sharedModelContainer)
        .commands {
            ChatTransferCommands(controller: chatTransferController)
            ConversationCommands(controller: conversationCommandController)
        }
#endif

#if os(macOS)
        Settings {
            if appSetupStateStore.isCompleted {
                SettingsView()
                    .modifier(SharedAppEnvironmentModifier(
                        chatTransferController: chatTransferController,
                        appSetupStateStore: appSetupStateStore,
                        appIntentRoutingController: appIntentRoutingController,
                        conversationCommandController: conversationCommandController,
                        conversationSessionController: conversationSessionController,
                        continuitySettingsStore: continuitySettingsStore,
                        nearbyLiveStateService: nearbyLiveStateService,
                        iCloudDriveSyncService: iCloudDriveSyncService,
                        shellCommandApprovalStore: shellCommandApprovalStore,
                        continuedProcessingTaskController: continuedProcessingTaskController,
                        localRuntimeResidencyController: localRuntimeResidencyController,
                        locale: appLanguage.locale
                    ))
                    .modifier(SettingsWindowRegistrationModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
            } else {
                SetupRequiredPlaceholderView()
                    .modifier(SharedAppEnvironmentModifier(
                        chatTransferController: chatTransferController,
                        appSetupStateStore: appSetupStateStore,
                        appIntentRoutingController: appIntentRoutingController,
                        conversationCommandController: conversationCommandController,
                        conversationSessionController: conversationSessionController,
                        continuitySettingsStore: continuitySettingsStore,
                        nearbyLiveStateService: nearbyLiveStateService,
                        iCloudDriveSyncService: iCloudDriveSyncService,
                        shellCommandApprovalStore: shellCommandApprovalStore,
                        continuedProcessingTaskController: continuedProcessingTaskController,
                        localRuntimeResidencyController: localRuntimeResidencyController,
                        locale: appLanguage.locale
                    ))
                    .modifier(SettingsWindowRegistrationModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
            }
        }

        WindowGroup("History Detail", id: "history-detail", for: UUID.self) { $entryID in
            if appSetupStateStore.isCompleted, let entryID {
                AuditHistoryDetailWindowView(entryID: entryID)
                    .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            } else if entryID == nil {
                ContentUnavailableView(
                    AppLocalization.string("History Entry Unavailable", default: "History Entry Unavailable"),
                    systemImage: "clock.badge.questionmark",
                    description: Text(AppLocalization.string("No audit record was provided for this window.", default: "No audit record was provided for this window."))
                )
            } else {
                SetupRequiredPlaceholderView()
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            }
        }

        WindowGroup("Tool Settings", id: "tool-settings-detail", for: String.self) { $toolRawValue in
            if appSetupStateStore.isCompleted, let toolRawValue {
                ToolSettingsDetailWindowView(toolRawValue: toolRawValue)
                    .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            } else if toolRawValue == nil {
                ContentUnavailableView(
                    AppLocalization.string("Tool Unavailable", default: "Tool Unavailable"),
                    systemImage: "wrench.adjustable",
                    description: Text(AppLocalization.string("No tool identifier was provided for this window.", default: "No tool identifier was provided for this window."))
                )
            } else {
                SetupRequiredPlaceholderView()
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            }
        }

        WindowGroup("Local Shell Runtime", id: "local-shell-runtime-settings") {
            if appSetupStateStore.isCompleted {
                LocalShellRuntimeSettingsWindowView()
                    .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            } else {
                SetupRequiredPlaceholderView()
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            }
        }

        WindowGroup("Shell Console", id: "local-shell-runtime-console") {
            if appSetupStateStore.isCompleted {
                LocalShellRuntimeConsoleWindowView()
                    .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            } else {
                SetupRequiredPlaceholderView()
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            }
        }

        WindowGroup("Downloaded Prompts", id: "downloaded-prompts", for: String.self) { $kindRawValue in
            if appSetupStateStore.isCompleted, let kindRawValue {
                DownloadedPromptPackagesWindowView(kindRawValue: kindRawValue)
                    .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            } else if kindRawValue == nil {
                ContentUnavailableView(
                    AppLocalization.string("Downloaded Prompts Unavailable", default: "Downloaded Prompts Unavailable"),
                    systemImage: "text.badge.questionmark",
                    description: Text(AppLocalization.string("No prompt category was provided for this window.", default: "No prompt category was provided for this window."))
                )
            } else {
                SetupRequiredPlaceholderView()
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            }
        }

        WindowGroup("Workshop Browser", id: "prompt-workshop", for: String.self) { $kindRawValue in
            if appSetupStateStore.isCompleted, let kindRawValue {
                WorkshopPromptBrowserWindowView(kindRawValue: kindRawValue)
                    .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            } else if kindRawValue == nil {
                ContentUnavailableView(
                    AppLocalization.string("Workshop Browser Unavailable", default: "Workshop Browser Unavailable"),
                    systemImage: "shippingbox",
                    description: Text(AppLocalization.string("No prompt category was provided for this window.", default: "No prompt category was provided for this window."))
                )
            } else {
                SetupRequiredPlaceholderView()
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            }
        }

        WindowGroup("Skill Workshop", id: "skill-workshop") {
            if appSetupStateStore.isCompleted {
                SkillWorkshopWindowView()
                    .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            } else {
                SetupRequiredPlaceholderView()
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            }
        }

        WindowGroup("Installed Skill", id: "installed-skill-detail", for: String.self) { $packageIdentifier in
            if appSetupStateStore.isCompleted, let packageIdentifier {
                InstalledSkillDetailWindowView(packageIdentifier: packageIdentifier)
                    .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            } else if packageIdentifier == nil {
                ContentUnavailableView(
                    AppLocalization.string("Installed Skill Unavailable", default: "Installed Skill Unavailable"),
                    systemImage: "sparkles",
                    description: Text(AppLocalization.string("No skill package was provided for this window.", default: "No skill package was provided for this window."))
                )
            } else {
                SetupRequiredPlaceholderView()
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            }
        }

        WindowGroup("Temperature Settings", id: "temperature-settings") {
            if appSetupStateStore.isCompleted {
                TemperatureSettingsWindowView(availableModels: [])
                    .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            } else {
                SetupRequiredPlaceholderView()
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            }
        }

        WindowGroup("About Document", id: "about-document", for: String.self) { $kindRawValue in
            if appSetupStateStore.isCompleted, let kindRawValue {
                AboutDocumentWindowView(kindRawValue: kindRawValue)
                    .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            } else if kindRawValue == nil {
                ContentUnavailableView(
                    AppLocalization.string("Document Unavailable", default: "Document Unavailable"),
                    systemImage: "doc.text",
                    description: Text(AppLocalization.string("No document was provided for this window.", default: "No document was provided for this window."))
                )
            } else {
                SetupRequiredPlaceholderView()
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            }
        }

        WindowGroup("Open Source Acknowledgements", id: "about-acknowledgements") {
            if appSetupStateStore.isCompleted {
                AboutAcknowledgementsWindowView(
                    acknowledgements: SettingsView.bundledAcknowledgements
                )
                .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
                .modelContainer(PersistenceController.sharedModelContainer)
                .environment(\.locale, appLanguage.locale)
            } else {
                SetupRequiredPlaceholderView()
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            }
        }

        WindowGroup("Debug", id: "debug-settings") {
            NavigationStack {
                DebugSettingsPage()
            }
            .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
            .modifier(SharedAppEnvironmentModifier(
                chatTransferController: chatTransferController,
                appSetupStateStore: appSetupStateStore,
                appIntentRoutingController: appIntentRoutingController,
                conversationCommandController: conversationCommandController,
                conversationSessionController: conversationSessionController,
                continuitySettingsStore: continuitySettingsStore,
                nearbyLiveStateService: nearbyLiveStateService,
                iCloudDriveSyncService: iCloudDriveSyncService,
                shellCommandApprovalStore: shellCommandApprovalStore,
                continuedProcessingTaskController: continuedProcessingTaskController,
                localRuntimeResidencyController: localRuntimeResidencyController,
                locale: appLanguage.locale
            ))
            .modelContainer(PersistenceController.sharedModelContainer)
        }
        .defaultSize(width: 860, height: 920)

        WindowGroup("On-Device Model Picker", id: "local-runtime-gallery-picker", for: String.self) { $encodedModel in
            if appSetupStateStore.isCompleted, let encodedModel {
                OnDeviceModelsGalleryPickerWindowView(encodedModel: encodedModel)
                    .modifier(RestoreSettingsWindowFocusOnDisappearModifier())
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            } else if encodedModel == nil {
                ContentUnavailableView(
                    AppLocalization.string("Model Picker Unavailable", default: "Model Picker Unavailable"),
                    systemImage: "shippingbox",
                    description: Text(AppLocalization.string("No model payload was provided for this window.", default: "No model payload was provided for this window."))
                )
            } else {
                SetupRequiredPlaceholderView()
                    .modelContainer(PersistenceController.sharedModelContainer)
                    .environment(\.locale, appLanguage.locale)
            }
        }
#endif
    }
}
