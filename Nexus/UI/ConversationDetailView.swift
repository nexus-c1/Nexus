import SwiftUI
import SwiftData
import Textual
import OSLog
#if os(macOS)
import AppKit
#elseif os(iOS)
import PhotosUI
import UIKit
import VisionKit
#endif

struct ConversationDetailView: View {
    enum ConversationActionDestination: Hashable {
        case map
    }

    static let transcriptBottomID = "transcript-bottom"
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "Messaging")

    @Environment(\.modelContext) var modelContext
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.scenePhase) var scenePhase
    @EnvironmentObject var chatTransferController: ChatTransferController
    @EnvironmentObject var conversationCommandController: ConversationCommandController
    @EnvironmentObject var conversationSessionController: ConversationSessionController
    @EnvironmentObject var nearbyLiveStateService: NearbyLiveStateService
    @EnvironmentObject var shellCommandApprovalStore: ShellCommandApprovalStore
    @EnvironmentObject var continuedProcessingTaskController: ContinuedProcessingTaskController
    @EnvironmentObject var localRuntimeResidencyController: OnDeviceModelResidencyController
    @EnvironmentObject var windowAttachmentDropController: WindowAttachmentDropController
    @AppStorage(DebugFeatureFlags.localRuntimeMemoryChartKey) var localRuntimeMemoryChartEnabled = false

    let conversation: Conversation
    let draftProject: Project?
    let onCommitDraftConversation: ((String, [ConversationAttachment]) -> Void)?
    let pendingInitialSubmission: PendingInitialConversationSubmission?
    let onConsumePendingInitialSubmission: () -> Void
    let onRequestRename: () -> Void
    let onRequestDeleteConversation: () -> Void

    @Query var allProjects: [Project]
    @Query(sort: \Branch.updatedAt, order: .reverse) var allBranches: [Branch]
    @Query(sort: \Turn.createdAt, order: .reverse) var allTurns: [Turn]
    @Query(sort: \GenerationRun.startedAt, order: .reverse) var allGenerationRuns: [GenerationRun]
    @Query(sort: \ToolCall.invokedAt, order: .forward) var allToolCalls: [ToolCall]
    @Query var allToolResults: [ToolResult]

    @State var selectedBranchID: UUID?
    @State var transcript: [ProjectedTurn] = []
    @State var composerText = ""
    @State var isSubmitting = false
    @State var submissionError: String?
    @State var graph: ConversationGraph?
    @State var isShowingGraph = false
    @State var isGraphLoading = false
    @State var isResolvingNodeSelection = false
    @State var queuedNodeSelection: GraphNode?
    @State var selectedContinuationTurnID: UUID?
    @State var isSelectingGraphNodes = false
    @State var selectedGraphNodeIDs: Set<UUID> = []
    @State var isComposerFocused = false
    @State var composerFieldHeight: CGFloat = 46
    @State var isShowingContinuationInfo = false
    @State var isShowingConversationActions = false
    @State var conversationActionsPath: [ConversationActionDestination] = []
    @State var pendingContinuationBranchType: BranchType?
    @State var submissionTask: Task<Void, Never>?
    @State var transcriptScrollTask: Task<Void, Never>?
    @State var currentThinkingText: String?
    @State var showsThinkingWidget = false
    @State var isThinkingWidgetExpanded = false
    @State var thinkingWidgetHideTask: Task<Void, Never>?
    @State var hasStartedAssistantResponse = false
    @State var lastAppliedLiveSnapshotSignature = ""
    @State var titleGenerationTask: Task<Void, Never>?
    @State var titleReviewTask: Task<Void, Never>?
    @State var nodeNamingTask: Task<Void, Never>?
    @State var isShowingTitleReview = false
    @State var suggestedTitleDraft = ""
    @State var customSuggestedTitle = ""
    @State var periodicRenameInterval = 5
    @State var activeGenerationModelLabel: String?
    @State var pendingGraphNodeDeletion: GraphNode?
    @State var isShowingDeleteBranchConfirmation = false
    @State var textSelectionTurn: ProjectedTurn?
    @State var pendingSharedExportFile: SharedExportFile?
    @State var isPreparingSharedExport = false
    @State var pendingAttachments: [ConversationAttachment] = []
    @State var isManagingAttachments = false
    @State var isImportingAttachments = false
#if os(iOS)
    @State var pendingAttachmentImportSource: AttachmentImportSource?
    @State var isPickingPhotoAttachments = false
    @State var selectedPhotoAttachmentItems: [PhotosPickerItem] = []
    @State var isCapturingCameraAttachment = false
    @State var isScanningDocumentAttachment = false
#endif
    @State var attachmentImportErrorMessage: String?
    @State var availableProjectFiles: [ProjectWorkspaceFileEntry] = []
    @State var voiceInputService = VoiceInputService()
#if os(iOS)
    @State var quickLookAttachmentRequest: AttachmentQuickLookRequest?
#endif

    init(
        conversation: Conversation,
        draftProject: Project? = nil,
        onCommitDraftConversation: ((String, [ConversationAttachment]) -> Void)? = nil,
        pendingInitialSubmission: PendingInitialConversationSubmission? = nil,
        onConsumePendingInitialSubmission: @escaping () -> Void = {},
        onRequestRename: @escaping () -> Void,
        onRequestDeleteConversation: @escaping () -> Void
    ) {
        self.conversation = conversation
        self.draftProject = draftProject
        self.onCommitDraftConversation = onCommitDraftConversation
        self.pendingInitialSubmission = pendingInitialSubmission
        self.onConsumePendingInitialSubmission = onConsumePendingInitialSubmission
        self.onRequestRename = onRequestRename
        self.onRequestDeleteConversation = onRequestDeleteConversation
    }

}
