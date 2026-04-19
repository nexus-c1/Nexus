import SwiftUI
import SwiftData
import Textual
import OSLog
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

extension ContentView {
    @ViewBuilder
    var renameConversationSheetContent: some View {
        if isCreatingProject {
            ConversationTitleEditorSheet(
                title: AppLocalization.string("New Project", default: "New Project"),
                message: AppLocalization.string("Create a managed project workspace and attach future conversations to it.", default: "Create a managed project workspace and attach future conversations to it."),
                fieldLabel: AppLocalization.string("Project Name", default: "Project Name"),
                fieldPrompt: AppLocalization.string("Enter project name", default: "Enter project name"),
                text: $newProjectTitle,
                confirmLabel: AppLocalization.string("Create", default: "Create"),
                onCancel: cancelCreateProject,
                onConfirm: createProject
            )
#if os(iOS)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
#endif
        } else if let conversation = renameConversation {
            ConversationTitleEditorSheet(
                title: AppLocalization.string("Rename Conversation", default: "Rename Conversation"),
                message: AppLocalization.string("Choose a custom title for this conversation.", default: "Choose a custom title for this conversation."),
                fieldLabel: AppLocalization.string("Conversation Title", default: "Conversation Title"),
                fieldPrompt: AppLocalization.string("Enter conversation title", default: "Enter conversation title"),
                text: $renameDraft,
                confirmLabel: AppLocalization.string("Save", default: "Save"),
                onCancel: cancelRenameConversation,
                onConfirm: {
                    applyRenameConversation(conversation)
                }
            )
#if os(iOS)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
#endif
        }
    }

#if os(macOS)
    func shellCommandApprovalSheet(for request: PendingShellCommandRequest) -> some View {
        ShellCommandApprovalSheet(
            command: request.command,
            summary: request.summary,
            suggestedPrefixRule: request.suggestedPrefixRule,
            onCancel: {
                shellCommandApprovalStore.denyPendingRequest()
            },
            onApprove: { rememberRule in
                shellCommandApprovalStore.approvePendingRequest(rememberRule: rememberRule)
            }
        )
    }
#endif

    var selectedConversation: Conversation? {
        if let selectedConversationID {
            return visibleConversations.first { $0.id == selectedConversationID }
        }
        return nil
    }

    var selectedProject: Project? {
        let effectiveProjectID = isDraftConversationActive ? draftConversationProjectID : selectedProjectID
        guard let effectiveProjectID else {
            return nil
        }

        return visibleProjects.first { $0.id == effectiveProjectID }
    }

    var draftConversationPreview: Conversation {
        Conversation(
            id: draftConversationID,
            projectID: draftConversationProjectID,
            title: AppLocalization.defaultConversationTitle
        )
    }

    var activeAttachmentDropConversationID: UUID? {
        if let selectedConversationID {
            return selectedConversationID
        }
        if isDraftConversationActive {
            return draftConversationID
        }
        return nil
    }

    var selectedRemoteConversationPresence: RemoteConversationPresence? {
        guard let selectedConversationID else {
            return nil
        }

        return remoteConversationPresences.first { $0.conversationID == selectedConversationID }
    }

    var selectedRemoteConversationSnapshot: PeerLiveSnapshot? {
        guard let selectedConversationID else {
            return nil
        }

        return nearbyLiveStateService.snapshots(for: selectedConversationID).first
    }

    var selectedPendingHandoffRoute: ConversationRoute? {
        guard let selectedConversationID,
              let pendingRoute = conversationSessionController.pendingRoute,
              pendingRoute.conversationID == selectedConversationID else {
            return nil
        }

        return pendingRoute
    }

    var renameConversation: Conversation? {
        guard let renameConversationID else {
            return nil
        }

        return visibleConversations.first { $0.id == renameConversationID }
    }

    var deleteConversation: Conversation? {
        guard let pendingDeleteConversationID else {
            return nil
        }

        return visibleConversations.first { $0.id == pendingDeleteConversationID }
    }

#if os(macOS)
    var pendingShellCommandRequest: PendingShellCommandRequest? {
        shellCommandApprovalStore.pendingRequest
    }

    var pendingShellCommandSheetBinding: Binding<Bool> {
        Binding(
            get: { pendingShellCommandRequest != nil },
            set: { isPresented in
                if isPresented == false {
                    shellCommandApprovalStore.denyPendingRequest()
                }
            }
        )
    }
#endif

    var selectedRemotePromotionKey: String {
        guard let snapshot = selectedRemoteConversationSnapshot else {
            return "none"
        }
        return "\(snapshot.route.conversationID.uuidString)-\(snapshot.updatedAt.timeIntervalSinceReferenceDate)"
    }

    var visibleConversations: [Conversation] {
        uniquedConversations(
            conversations
                .filter { $0.archived == false }
        )
            .sorted {
                if $0.pinned != $1.pinned {
                    return $0.pinned && !$1.pinned
                }
                return $0.updatedAt > $1.updatedAt
            }
    }

    var visibleProjects: [Project] {
        projects
            .filter { $0.archived == false }
            .sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt {
                    return lhs.updatedAt > rhs.updatedAt
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
    }

    var remoteConversationPresences: [RemoteConversationPresence] {
        return nearbyLiveStateService.remoteConversationPresences(
            excluding: Set(visibleConversations.map(\.id))
        )
    }

    var filteredRemoteConversationPresences: [RemoteConversationPresence] {
        let query = conversationSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.isEmpty == false else {
            return remoteConversationPresences
        }

        return remoteConversationPresences.filter { presence in
            presence.title.localizedCaseInsensitiveContains(query) ||
            presence.peerDisplayName.localizedCaseInsensitiveContains(query)
        }
    }

    var standaloneConversations: [Conversation] {
        filteredConversations(visibleConversations.filter { $0.projectID == nil })
    }

    func projectConversations(_ project: Project) -> [Conversation] {
        filteredConversations(
            visibleConversations.filter { $0.projectID == project.id }
        )
    }

    var filteredProjects: [Project] {
        let query = conversationSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.isEmpty == false else {
            return visibleProjects
        }

        return visibleProjects.filter { project in
            project.title.localizedCaseInsensitiveContains(query) ||
            projectConversations(project).isEmpty == false
        }
    }

    var sidebarSelectionIDs: [UUID] {
        var ids = Set(visibleConversations.map(\.id))
        ids.formUnion(remoteConversationPresences.map(\.conversationID))
        if let pendingConversationID = conversationSessionController.pendingConversationID {
            ids.insert(pendingConversationID)
        }
        return ids.sorted { $0.uuidString < $1.uuidString }
    }

    var spotlightIndexSignature: String {
        let projectSignature = visibleProjects
            .map { "\($0.id.uuidString)#\($0.updatedAt.timeIntervalSinceReferenceDate)" }
            .joined(separator: "|")
        let conversationSignature = visibleConversations
            .map { "\($0.id.uuidString)#\($0.updatedAt.timeIntervalSinceReferenceDate)#\($0.archived)#\($0.pinned)" }
            .joined(separator: "|")
        return "\(projectSignature)||\(conversationSignature)"
    }

    func createConversation() {
        activeProjectNavigationID = nil
        isDraftConversationActive = true
        draftConversationID = UUID()
        pendingInitialConversationSubmission = nil
        draftConversationProjectID = nil
        selectedConversationID = nil
        selectedProjectID = nil
        preferredCompactColumn = .detail
    }

    func createConversation(in project: Project) {
        activeProjectNavigationID = nil
        isDraftConversationActive = true
        draftConversationID = UUID()
        pendingInitialConversationSubmission = nil
        draftConversationProjectID = project.id
        selectedProjectID = project.id
        selectedConversationID = nil
        expandedProjectIDs.insert(project.id)
        preferredCompactColumn = .detail
    }

    func beginCreateProject() {
        cancelRenameConversation()
        pendingInitialConversationSubmission = nil
        newProjectTitle = ""
        isCreatingProject = true
    }

    func cancelCreateProject() {
        isCreatingProject = false
        newProjectTitle = ""
    }

    func createProject() {
        let store = SwiftDataConversationStore(modelContext: modelContext, deviceID: AppDevice.currentID)
        do {
            activeProjectNavigationID = nil
            let project = try store.createProject(title: newProjectTitle)
            isDraftConversationActive = false
            draftConversationProjectID = nil
            pendingInitialConversationSubmission = nil
            selectedProjectID = project.id
            selectedConversationID = nil
            expandedProjectIDs.insert(project.id)
            isCreatingProject = false
            newProjectTitle = ""
        } catch {
            transferErrorMessage = error.localizedDescription
        }
    }

    func openProject(_ projectID: UUID) {
        guard visibleProjects.contains(where: { $0.id == projectID }) else {
            transferErrorMessage = ConversationDataError.projectNotFound(projectID).localizedDescription
            return
        }
        activeProjectNavigationID = projectID
        isDraftConversationActive = false
        pendingInitialConversationSubmission = nil
        draftConversationProjectID = nil
        selectedProjectID = projectID
        selectedConversationID = nil
        if expandedProjectIDs.contains(projectID) == false {
            expandedProjectIDs.insert(projectID)
        }
        preferredCompactColumn = .detail
    }

    func openProject(_ project: NexusProjectEntity) {
        openProject(project.id)
    }

    func openConversation(_ conversationID: UUID) {
        guard let conversation = visibleConversations.first(where: { $0.id == conversationID }) else {
            transferErrorMessage = ConversationDataError.conversationNotFound(conversationID).localizedDescription
            return
        }
        activeProjectNavigationID = nil
        isDraftConversationActive = false
        draftConversationProjectID = nil
        selectedConversationID = conversationID
        pendingInitialConversationSubmission = nil
        selectedProjectID = conversation.projectID
        preferredCompactColumn = .detail
    }

    func openConversation(_ conversation: NexusConversationEntity, initialMessage: String? = nil) {
        if let route = try? NexusAppIntentSupport.route(forConversationID: conversation.id) {
            conversationSessionController.handleIncomingRoute(route)
        }
        openConversation(conversation.id)

        guard let initialMessage,
              initialMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return
        }
        pendingInitialConversationSubmission = PendingInitialConversationSubmission(
            conversationID: conversation.id,
            message: initialMessage,
            attachments: []
        )
    }

    func processPendingAppIntentActions() {
        for action in appIntentRoutingController.drainPendingActions() {
            switch action {
            case .openConversation(let id, let initialMessage):
                do {
                    let entity = try NexusAppIntentSupport.conversationEntity(id: id)
                    openConversation(entity, initialMessage: initialMessage)
                } catch {
                    transferErrorMessage = error.localizedDescription
                }

            case .openProject(let id):
                do {
                    let project = try NexusAppIntentSupport.projectEntity(id: id)
                    openProject(project)
                } catch {
                    transferErrorMessage = error.localizedDescription
                }
            }
        }
    }

    func commitDraftConversation(with message: String, attachments: [ConversationAttachment] = []) {
        let normalizedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedMessage.isEmpty == false || attachments.isEmpty == false else {
            return
        }

        let store = SwiftDataConversationStore(modelContext: modelContext, deviceID: AppDevice.currentID)
        do {
            let conversation = try store.createConversation(projectID: draftConversationProjectID)
            selectedConversationID = conversation.id
            selectedProjectID = conversation.projectID
            pendingInitialConversationSubmission = PendingInitialConversationSubmission(
                conversationID: conversation.id,
                message: normalizedMessage,
                attachments: attachments
            )
            draftConversationProjectID = nil
            isDraftConversationActive = false
            draftConversationID = UUID()
        } catch {
            transferErrorMessage = error.localizedDescription
        }
    }

    func consumePendingInitialConversationSubmission(for conversationID: UUID) {
        guard pendingInitialConversationSubmission?.conversationID == conversationID else {
            return
        }
        pendingInitialConversationSubmission = nil
    }

    func openRemoteConversationPresence(_ conversationID: UUID) {
        activeProjectNavigationID = nil
        isDraftConversationActive = false
        draftConversationProjectID = nil
        pendingInitialConversationSubmission = nil
        selectedProjectID = nil
        selectedConversationID = conversationID
        preferredCompactColumn = .detail
    }

    func toggleProjectExpansion(_ projectID: UUID) {
        withAnimation(.easeInOut(duration: 0.2)) {
            if expandedProjectIDs.contains(projectID) {
                expandedProjectIDs.remove(projectID)
            } else {
                expandedProjectIDs.insert(projectID)
            }
        }
    }

    func isProjectExpanded(_ projectID: UUID) -> Bool {
        expandedProjectIDs.contains(projectID)
    }

    private func filteredConversations(_ conversations: [Conversation]) -> [Conversation] {
        let query = conversationSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.isEmpty == false else {
            return uniquedConversations(conversations)
        }

        return uniquedConversations(conversations).filter { conversation in
            conversation.title.localizedCaseInsensitiveContains(query) ||
            conversationSearchMatchesByID[conversation.id] != nil
        }
    }

    private func uniquedConversations(_ conversations: [Conversation]) -> [Conversation] {
        var seenIDs = Set<UUID>()
        return conversations.filter { conversation in
            seenIDs.insert(conversation.id).inserted
        }
    }

    func beginExportChat() {
        guard let conversationID = selectedConversation?.id else {
            transferErrorMessage = AppLocalization.string("Select a conversation to export.", default: "Select a conversation to export.")
            return
        }

        let service = ChatArchiveService(modelContext: modelContext)
        do {
            let export = try service.makeExportDocument(conversationID: conversationID)
            exportDocument = export.document
            exportFilename = export.filename
            isExportingChat = true
        } catch {
            transferErrorMessage = error.localizedDescription
        }
    }

    func handleIncomingDocumentURL(_ url: URL) {
        let pathExtension = url.pathExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        Task {
            do {
                switch pathExtension {
                case "ncc":
                    let preview = try ChatArchiveService(modelContext: modelContext).previewImport(from: url)
                    pendingArchiveImportRequest = PendingArchiveImportRequest(
                        kind: .chat,
                        url: url,
                        title: preview.title,
                        subtitle: AppLocalization.string("Nexus Chat Archive", default: "Nexus Chat Archive"),
                        detailLines: [
                            AppLocalization.format("Exported %@", default: "Exported %@", preview.exportedAt.formatted(date: .abbreviated, time: .shortened)),
                            AppLocalization.format("Updated %@", default: "Updated %@", preview.updatedAt.formatted(date: .abbreviated, time: .shortened)),
                            AppLocalization.format("%lld branches", default: "%lld branches", preview.branchCount),
                            AppLocalization.format("%lld turns", default: "%lld turns", preview.turnCount)
                        ]
                    )
                case "ncp":
                    let preview = try await ProjectArchiveService(modelContext: modelContext).previewImport(from: url)
                    pendingArchiveImportRequest = PendingArchiveImportRequest(
                        kind: .project,
                        url: url,
                        title: preview.title,
                        subtitle: AppLocalization.string("Nexus Project Archive", default: "Nexus Project Archive"),
                        detailLines: [
                            AppLocalization.format("Exported %@", default: "Exported %@", preview.exportedAt.formatted(date: .abbreviated, time: .shortened)),
                            AppLocalization.format("Updated %@", default: "Updated %@", preview.updatedAt.formatted(date: .abbreviated, time: .shortened)),
                            AppLocalization.format("%lld files", default: "%lld files", preview.fileCount),
                            AppLocalization.format("%@ total", default: "%@ total", ByteCountFormatter.string(fromByteCount: preview.totalBytes, countStyle: .file)),
                            preview.allowsSystemMemoryContext
                                ? AppLocalization.string("System memory: shared", default: "System memory: shared")
                                : AppLocalization.string("System memory: isolated", default: "System memory: isolated")
                        ]
                    )
                default:
                    return
                }
            } catch {
                transferErrorMessage = error.localizedDescription
            }
        }
    }

    func handleWindowDrop(_ urls: [URL]) -> Bool {
        let droppedURLs = urls.filter { $0.isFileURL }
        guard droppedURLs.isEmpty == false else {
            return false
        }

        let archiveExtensions = Set(["ncc", "ncp"])
        if droppedURLs.count == 1,
           let droppedURL = droppedURLs.first,
           archiveExtensions.contains(droppedURL.pathExtension.lowercased()) {
            handleIncomingDocumentURL(droppedURL)
            return true
        }

        guard let conversationID = activeAttachmentDropConversationID else {
            transferErrorMessage = AppLocalization.string(
                "Select or create a conversation before dropping attachments.",
                default: "Select or create a conversation before dropping attachments."
            )
            return false
        }

        windowAttachmentDropController.queue(urls: droppedURLs, for: conversationID)
        return true
    }

    func confirmArchiveImport(_ request: PendingArchiveImportRequest) {
        defer {
            pendingArchiveImportRequest = nil
        }

        Task {
            do {
                switch request.kind {
                case .chat:
                    let conversation = try ChatArchiveService(modelContext: modelContext).importChat(from: request.url)
                    selectedConversationID = conversation.id
                    selectedProjectID = conversation.projectID
                    preferredCompactColumn = .detail
                    updateTransferSelection()
                case .project:
                    let project = try await ProjectArchiveService(modelContext: modelContext).importProject(from: request.url)
                    openProject(project.id)
                }
            } catch {
                transferErrorMessage = error.localizedDescription
            }
        }
    }

    func importChat(from url: URL) {
        let service = ChatArchiveService(modelContext: modelContext)
        do {
            let conversation = try service.importChat(from: url)
            selectedConversationID = conversation.id
            updateTransferSelection()
        } catch {
            transferErrorMessage = error.localizedDescription
        }
    }

    func updateTransferSelection() {
        chatTransferController.updateSelection(
            conversationID: selectedConversation?.id,
            title: selectedConversation?.title
        )
        conversationCommandController.updateRootState(hasConversationSelection: selectedConversation != nil)
    }

    func updateSelectionState() {
        updateTransferSelection()

        if selectedConversation == nil,
           selectedRemoteConversationPresence == nil,
           selectedPendingHandoffRoute == nil {
            if conversationSessionController.currentRoute != nil {
                conversationSessionController.updateCurrentRoute(nil)
            }
            if nearbyLiveStateService.hasPublishedLocalState {
                nearbyLiveStateService.updateLocalRoute(nil, title: nil, isGenerating: false, transcript: [], thinkingText: nil)
            }
        }
    }

    func promoteSelectedRemoteConversation() {
        synchronizeSelectedRemoteConversationIfNeeded()
    }

    func synchronizeSelectedRemoteConversationIfNeeded() {
        guard let snapshot = selectedRemoteConversationSnapshot else {
            return
        }
        guard remotePromotionConversationID != snapshot.route.conversationID else {
            return
        }

        remotePromotionConversationID = snapshot.route.conversationID
        defer {
            remotePromotionConversationID = nil
        }

        do {
            let importedConversation = try importRemoteConversation(from: snapshot)
            selectedConversationID = importedConversation.id
            updateTransferSelection()
        } catch {
            transferErrorMessage = error.localizedDescription
        }
    }

    func importRemoteConversation(from snapshot: PeerLiveSnapshot) throws -> Conversation {
        let service = NearbyConversationImportService(modelContext: modelContext)
        return try service.upsertConversation(from: snapshot)
    }

    func requestStopForSelectedRemoteConversation() {
        guard let snapshot = selectedRemoteConversationSnapshot else {
            return
        }
        nearbyLiveStateService.requestRemoteStop(for: snapshot.route)
    }

    var transferErrorBinding: Binding<Bool> {
        Binding(
            get: { transferErrorMessage != nil },
            set: { newValue in
                if !newValue {
                    transferErrorMessage = nil
                }
            }
        )
    }

    var renameSheetBinding: Binding<Bool> {
        Binding(
            get: { isCreatingProject || renameConversationID != nil },
            set: { newValue in
                if !newValue {
                    if isCreatingProject {
                        cancelCreateProject()
                    } else {
                        cancelRenameConversation()
                    }
                }
            }
        )
    }

    var deleteConversationBinding: Binding<Bool> {
        Binding(
            get: { pendingDeleteConversationID != nil },
            set: { newValue in
                if !newValue {
                    cancelDeleteConversation()
                }
            }
        )
    }

    func beginRenameConversation(_ conversationID: UUID) {
        guard let conversation = visibleConversations.first(where: { $0.id == conversationID }) else {
            return
        }
        cancelCreateProject()
        renameConversationID = conversationID
        renameDraft = conversation.title
    }

    func cancelRenameConversation() {
        renameConversationID = nil
        renameDraft = ""
    }

    func beginDeleteConversation(_ conversationID: UUID) {
        guard visibleConversations.contains(where: { $0.id == conversationID }) else {
            return
        }
        pendingDeleteConversationID = conversationID
    }

    func cancelDeleteConversation() {
        pendingDeleteConversationID = nil
    }

    func applyRenameConversation(_ conversation: Conversation) {
        let service = ConversationTitleService(modelContext: modelContext)
        do {
            try service.renameConversation(conversation, to: renameDraft)
            updateTransferSelection()
        } catch {
            transferErrorMessage = error.localizedDescription
        }
        cancelRenameConversation()
    }

    func archiveConversation(_ conversationID: UUID) {
        guard let conversation = visibleConversations.first(where: { $0.id == conversationID }) else {
            return
        }

        conversation.archived = true
        conversation.updatedAt = .now

        do {
            try modelContext.save()
            if selectedConversationID == conversation.id {
                selectedConversationID = nil
            }
            updateTransferSelection()
        } catch {
            transferErrorMessage = error.localizedDescription
        }
    }

    func applyDeleteConversation(_ conversation: Conversation) {
        let service = ConversationDeletionService(modelContext: modelContext)
        do {
            try service.deleteConversation(conversationID: conversation.id)
            if selectedConversationID == conversation.id {
                selectedConversationID = nil
            }
            updateTransferSelection()
            iCloudDriveSyncService.synchronizeNow()
        } catch {
            transferErrorMessage = error.localizedDescription
        }
        cancelDeleteConversation()
    }
}
