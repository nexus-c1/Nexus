import SwiftUI
import SwiftData
import Textual
import OSLog
#if os(iOS) && !targetEnvironment(macCatalyst)
import AppIntents
#endif
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct ContentView: View {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "ContentView")

    @Environment(\.modelContext) var modelContext
    @EnvironmentObject var chatTransferController: ChatTransferController
    @EnvironmentObject var appIntentRoutingController: NexusAppIntentRoutingController
    @EnvironmentObject var conversationCommandController: ConversationCommandController
    @EnvironmentObject var conversationSessionController: ConversationSessionController
    @EnvironmentObject var nearbyLiveStateService: NearbyLiveStateService
    @EnvironmentObject var shellCommandApprovalStore: ShellCommandApprovalStore
    @EnvironmentObject var continuedProcessingTaskController: ContinuedProcessingTaskController
    @EnvironmentObject var iCloudDriveSyncService: ICloudDriveSyncService
    @EnvironmentObject var documentOpenController: DocumentOpenController
    @EnvironmentObject var windowAttachmentDropController: WindowAttachmentDropController
    @Query(sort: \Project.updatedAt, order: .reverse) var projects: [Project]
    @Query(sort: \Conversation.updatedAt, order: .reverse) var conversations: [Conversation]

    @State var expandedProjectIDs: Set<UUID> = []
    @State var selectedProjectID: UUID?
    @State var selectedConversationID: UUID?
    @State var isDraftConversationActive = false
    @State var draftConversationID = UUID()
    @State var draftConversationProjectID: UUID?
    @State var pendingInitialConversationSubmission: PendingInitialConversationSubmission?
    @State var isExportingChat = false
    @State var isImportingChat = false
    @State var exportDocument: ChatArchiveDocument?
    @State var exportFilename = AppLocalization.chatArchiveBaseName
    @State var transferErrorMessage: String?
    @State var isShowingSettings = false
    @State var remotePromotionConversationID: UUID?
    @State var renameConversationID: UUID?
    @State var renameDraft = ""
    @State var isCreatingProject = false
    @State var newProjectTitle = ""
    @State var pendingDeleteConversationID: UUID?
    @State var conversationSearchText = ""
    @State var conversationSearchMatchesByID: [UUID: ConversationSidebarSearchMatch] = [:]
    @State var isBuildingConversationSearchIndex = false
    @State var indexedConversationCount = 0
    @State var totalConversationCountToIndex = 0
    @State var activeProjectNavigationID: UUID?
    @State var preferredCompactColumn: NavigationSplitViewColumn = .sidebar
    @State var pendingArchiveImportRequest: PendingArchiveImportRequest?
    @State var isAttachmentDropTargeted = false

    var body: some View {
        contentView
    }

    private var contentView: some View {
        promotionTaskContent
    }

    private var promotionTaskContent: some View {
        shellApprovalSheetContent
            .task(id: selectedRemotePromotionKey) {
                synchronizeSelectedRemoteConversationIfNeeded()
            }
    }

    private var shellApprovalSheetContent: some View {
#if os(macOS)
        return AnyView(
            deleteConversationAlertContent
                .sheet(isPresented: pendingShellCommandSheetBinding) {
                    if let request = pendingShellCommandRequest {
                        shellCommandApprovalSheet(for: request)
                    }
                }
        )
#else
        return AnyView(deleteConversationAlertContent)
#endif
    }

    private var deleteConversationAlertContent: some View {
        renameSheetContent
            .alert(AppLocalization.string("Delete Conversation?", default: "Delete Conversation?"), isPresented: deleteConversationBinding, presenting: deleteConversation) { conversation in
                Button(AppLocalization.string("Delete", default: "Delete"), role: .destructive) {
                    applyDeleteConversation(conversation)
                }
                Button(AppLocalization.string("Cancel", default: "Cancel"), role: .cancel) {
                    cancelDeleteConversation()
                }
            } message: { conversation in
                Text(
                    AppLocalization.format(
                        "Delete “%@”? This removes the chat and all branches permanently.",
                        default: "Delete “%@”? This removes the chat and all branches permanently.",
                        conversation.title
                    )
                )
            }
    }

    private var renameSheetContent: some View {
        settingsSheetContent
            .sheet(isPresented: renameSheetBinding) {
                renameConversationSheetContent
            }
    }

    private var settingsSheetContent: some View {
        alertsAndImportExportContent
            .sheet(isPresented: $isShowingSettings) {
                SettingsView()
#if os(iOS)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
#endif
            }
    }

    private var alertsAndImportExportContent: some View {
        routeAndSelectionObserverContent
            .fileExporter(
                isPresented: $isExportingChat,
                document: exportDocument ?? ChatArchiveDocument(data: Data()),
                contentType: .nexusCompressedChat,
                defaultFilename: exportFilename
            ) { result in
                if case .failure(let error) = result {
                    transferErrorMessage = error.localizedDescription
                }
                exportDocument = nil
            }
            .fileImporter(
                isPresented: $isImportingChat,
                allowedContentTypes: [.nexusCompressedChat]
            ) { result in
                switch result {
                case .success(let url):
                    importChat(from: url)
                case .failure(let error):
                    transferErrorMessage = error.localizedDescription
                }
            }
            .alert(AppLocalization.string("Transfer Error", default: "Transfer Error"), isPresented: transferErrorBinding) {
                Button(AppLocalization.string("OK", default: "OK"), role: .cancel) {}
            } message: {
                Text(transferErrorMessage ?? AppLocalization.string("An unknown transfer error occurred.", default: "An unknown transfer error occurred."))
            }
            .sheet(item: $pendingArchiveImportRequest) { request in
                ArchivePreviewSheet(
                    model: request.previewSheetModel,
                    onClose: {
                        pendingArchiveImportRequest = nil
                    },
                    onConfirm: {
                        confirmArchiveImport(request)
                    }
                )
            }
    }

    private var routeAndSelectionObserverContent: some View {
        contentBaseView
            .onAppear {
                updateSelectionState()
                processPendingAppIntentActions()
            }
            .onChange(of: sidebarSelectionIDs) { _, ids in
                guard let current = selectedConversationID else {
                    updateSelectionState()
                    return
                }

                if !ids.contains(current) {
                    if conversationSessionController.pendingConversationID == current {
                        updateSelectionState()
                        return
                    }
                    selectedConversationID = nil
                }
                updateSelectionState()
            }
            .onChange(of: selectedConversationID) { _, _ in
                updateSelectionState()
            }
            .onChange(of: selectedProjectID) { _, _ in
                updateSelectionState()
            }
            .onChange(of: conversationSessionController.incomingRouteToken) { _, _ in
                if let conversationID = conversationSessionController.pendingConversationID {
                    selectedConversationID = conversationID
                    if let conversation = conversations.first(where: { $0.id == conversationID }) {
                        selectedProjectID = conversation.projectID
                    }
                }
                updateSelectionState()
            }
            .onChange(of: conversationCommandController.newConversationRequestToken) { _, _ in
                createConversation()
            }
            .onChange(of: appIntentRoutingController.pendingActionToken) { _, _ in
                processPendingAppIntentActions()
            }
            .onChange(of: chatTransferController.exportRequestToken) { _, _ in
                beginExportChat()
            }
            .onChange(of: chatTransferController.importRequestToken) { _, _ in
                isImportingChat = true
            }
            .onAppear {
                if let url = documentOpenController.consume() {
                    handleIncomingDocumentURL(url)
                }
                NexusSpotlightIndexer.indexCurrentContent()
            }
            .task(id: conversationSearchTaskKey) {
                await rebuildConversationSearchIndexIfNeeded()
            }
            .onChange(of: spotlightIndexSignature) { _, _ in
                NexusSpotlightIndexer.indexCurrentContent()
            }
            .onChange(of: documentOpenController.pendingURL) { _, url in
                guard let url else {
                    return
                }
                _ = documentOpenController.consume()
                handleIncomingDocumentURL(url)
            }
#if os(macOS)
            .dropDestination(for: URL.self) { urls, _ in
                handleWindowDrop(urls)
            } isTargeted: { isTargeted in
                isAttachmentDropTargeted = isTargeted
            }
            .overlay {
                if isAttachmentDropTargeted {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                        .padding(12)
                        .allowsHitTesting(false)
                }
            }
#endif
    }

    private var contentBaseView: AnyView {
        AnyView(splitViewContent)
    }

}

struct PendingArchiveImportRequest: Identifiable {
    enum Kind {
        case chat
        case project
    }

    let id = UUID()
    let kind: Kind
    let url: URL
    let title: String
    let subtitle: String
    let detailLines: [String]

    var previewSheetModel: ArchivePreviewSheetModel {
        ArchivePreviewSheetModel(
            navigationTitle: kind == .chat
                ? AppLocalization.string("Import Chat", default: "Import Chat")
                : AppLocalization.string("Import Project", default: "Import Project"),
            title: title,
            subtitle: subtitle,
            detailLines: detailLines,
            actionLabel: AppLocalization.string("Import", default: "Import")
        )
    }
}

#Preview {
    let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
    let continuitySettingsStore = ContinuitySettingsStore(
        modelContainer: container,
        runtimeICloudStatus: ICloudRuntimeStatus(
            containerIdentifier: nil,
            isCapabilityConfigured: false,
            userRequestedSyncAtLaunch: false,
            isCloudKitRuntimeEnabled: false,
            storageMode: .inMemory,
            launchErrorMessage: nil
        )
    )

    ContentView()
        .environmentObject(ChatTransferController())
        .environmentObject(ConversationCommandController())
        .environmentObject(ConversationSessionController())
        .environmentObject(continuitySettingsStore)
        .environmentObject(ShellCommandApprovalStore())
        .environmentObject(ContinuedProcessingTaskController())
        .environmentObject(
            ICloudDriveSyncService(
                modelContainer: container,
                continuitySettingsStore: continuitySettingsStore
            )
        )
        .environmentObject(DocumentOpenController())
        .environmentObject(WindowAttachmentDropController())
        .environmentObject(
            NearbyLiveStateService(
                modelContainer: container,
                continuitySettingsStore: continuitySettingsStore
            )
        )
        .modelContainer(container)
}
