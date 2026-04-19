import SwiftUI
import SwiftData
import Textual
import OSLog
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif


extension ConversationDetailView {
    func synchronizeSelectedBranch() {
        guard isDraftConversation == false else {
            selectedBranchID = nil
            selectedContinuationTurnID = nil
            pendingContinuationBranchType = nil
            return
        }
        Self.logger.debug("synchronizeSelectedBranch conversation=\(conversation.id.uuidString, privacy: .public) selectedBranch=\(selectedBranchID?.uuidString ?? "nil", privacy: .public) primaryBranch=\(primaryBranch?.id.uuidString ?? "nil", privacy: .public)")
        if let selectedBranchID, let selectedBranch = branches.first(where: { $0.id == selectedBranchID }) {
            if let selectedContinuationTurnID,
               continuationTurnIDIsValid(selectedContinuationTurnID, for: selectedBranch) {
                return
            }

            selectedContinuationTurnID = selectedBranch.headTurnID
            pendingContinuationBranchType = nil
            return
        }
        selectedBranchID = primaryBranch?.id
        selectedContinuationTurnID = primaryBranch?.headTurnID
        pendingContinuationBranchType = nil
    }

    func handleBranchesChanged() {
        guard isDraftConversation == false else {
            return
        }
        synchronizeSelectedBranch()
        reloadTranscript()
        persistContinuationSnapshot()
        updateCommandState()
    }

    func applyIncomingRouteIfNeeded() {
        guard isDraftConversation == false else {
            return
        }
        guard let route = conversationSessionController.routeToApply(for: conversation.id) else {
            return
        }

        guard let targetBranch = branches.first(where: { $0.id == route.branchID }) ?? primaryBranch else {
            return
        }

        selectedBranchID = targetBranch.id

        if let turnID = route.turnID, continuationTurnIDIsValid(turnID, for: targetBranch) {
            selectedContinuationTurnID = turnID
        } else {
            selectedContinuationTurnID = targetBranch.headTurnID
        }
        pendingContinuationBranchType = nil

        conversationSessionController.consumeIncomingRoute(for: conversation.id)
    }

    func reloadTranscript() {
        guard isDraftConversation == false else {
            transcript = []
            return
        }
        guard let branch = selectedBranch else {
            Self.logger.debug("reloadTranscript empty conversation=\(conversation.id.uuidString, privacy: .public) reason=no-branch")
            transcript = []
            return
        }

        let projection = DefaultConversationProjectionService(modelContext: modelContext)
        do {
            let requestedHeadTurnID = resolvedContinuationTurnID(for: branch)
            transcript = try projection.projectTranscript(
                conversationID: conversation.id,
                branchID: branch.id,
                headTurnID: requestedHeadTurnID
            )
            Self.logger.debug("reloadTranscript success conversation=\(conversation.id.uuidString, privacy: .public) branch=\(branch.id.uuidString, privacy: .public) head=\(requestedHeadTurnID?.uuidString ?? "nil", privacy: .public) count=\(transcript.count, privacy: .public)")
        } catch {
            transcript = []
            submissionError = error.localizedDescription
            Self.logger.error("reloadTranscript failed conversation=\(conversation.id.uuidString, privacy: .public) branch=\(branch.id.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
        }
    }

    func scheduleTranscriptScroll(using proxy: ScrollViewProxy, animated: Bool) {
        transcriptScrollTask?.cancel()
        transcriptScrollTask = Task { @MainActor in
            await Task.yield()
            guard Task.isCancelled == false else {
                return
            }

            let action = {
                proxy.scrollTo(Self.transcriptBottomID, anchor: .bottom)
            }

            if animated {
                withAnimation(.easeOut(duration: 0.2)) {
                    action()
                }
            } else {
                action()
            }

            // The first transcript render can finish sizing after the initial
            // scroll request, especially on iOS. Re-apply the bottom scroll
            // once layout has settled so the first exchange stays visible.
            try? await Task.sleep(for: .milliseconds(50))
            guard Task.isCancelled == false else {
                return
            }

            if animated {
                withAnimation(.easeOut(duration: 0.2)) {
                    action()
                }
            } else {
                action()
            }
        }
    }

    func persistContinuationSnapshot() {
        guard isDraftConversation == false else {
            return
        }
        guard let branch = selectedBranch else {
            Self.logger.debug("persistContinuationSnapshot clearing route conversation=\(conversation.id.uuidString, privacy: .public)")
            conversationSessionController.updateCurrentRoute(nil)
            publishContinuationState(route: nil)
            return
        }

        let service = SwiftDataActivityContinuationService(modelContext: modelContext)
        do {
            let resolvedTurnID = resolvedContinuationTurnID(for: branch) ?? transcript.last?.id
            let snapshot = try service.saveSnapshot(
                conversationID: conversation.id,
                branchID: branch.id,
                turnID: resolvedTurnID,
                scrollAnchor: resolvedTurnID?.uuidString
            )
            let route = ConversationRoute(
                conversationID: snapshot.conversationID,
                branchID: snapshot.branchID,
                turnID: snapshot.turnID,
                scrollAnchor: snapshot.scrollAnchor
            )
            Self.logger.debug("persistContinuationSnapshot saved conversation=\(conversation.id.uuidString, privacy: .public) branch=\(branch.id.uuidString, privacy: .public) turn=\(route.turnID?.uuidString ?? "nil", privacy: .public) transcriptCount=\(transcript.count, privacy: .public)")
            conversationSessionController.updateCurrentRoute(route)
            publishContinuationState(route: route)
        } catch {
            Self.logger.error("persistContinuationSnapshot failed conversation=\(conversation.id.uuidString, privacy: .public) branch=\(branch.id.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            submissionError = error.localizedDescription
        }
    }

    private func resolvedContinuationTurnID(for branch: Branch) -> UUID? {
        guard let selectedContinuationTurnID else {
            return branch.headTurnID
        }

        if continuationTurnIDIsValid(selectedContinuationTurnID, for: branch) {
            return selectedContinuationTurnID
        }

        Self.logger.notice(
            "continuation head invalid, falling back to branch head conversation=\(conversation.id.uuidString, privacy: .public) branch=\(branch.id.uuidString, privacy: .public) invalidHead=\(selectedContinuationTurnID.uuidString, privacy: .public) branchHead=\(branch.headTurnID?.uuidString ?? "nil", privacy: .public)"
        )
        self.selectedContinuationTurnID = branch.headTurnID
        return branch.headTurnID
    }

    func publishContinuationState(route: ConversationRoute? = nil) {
        guard isDraftConversation == false else {
            return
        }
        let resolvedRoute = route ?? conversationSessionController.currentRoute
        nearbyLiveStateService.updateLocalRoute(
            resolvedRoute,
            title: resolvedRoute == nil ? nil : conversation.title,
            isGenerating: isSubmitting || transcript.contains(where: {
                $0.role == .assistant && ($0.status == .pending || $0.status == .generating)
            }),
            transcript: transcript,
            thinkingText: currentThinkingText
        )
    }

    func openGraph() {
        dismissKeyboard()
        loadGraph()
        isShowingGraph = true
        updateCommandState()
    }

    func closeGraph() {
        isShowingGraph = false
        resetGraphSelection()
        updateCommandState()
    }

    func loadGraphIfVisible() {
        guard isShowingGraph else {
            return
        }
        loadGraph()
    }

    func loadGraph() {
        let service = DefaultConversationGraphService(modelContext: modelContext)
        isGraphLoading = true
        do {
            graph = try service.projectGraph(conversationID: conversation.id)
        } catch {
            submissionError = error.localizedDescription
        }
        isGraphLoading = false
    }

    func selectContinuationNode(_ node: GraphNode) {
        dismissKeyboard()
        guard !isSelectingGraphNodes else {
            return
        }
        guard !isResolvingNodeSelection else {
            queuedNodeSelection = node
            return
        }

        isResolvingNodeSelection = true
        let resolver = DefaultBranchResolver(modelContext: modelContext)

        do {
            let targetBranchID: UUID
            if node.isBranchHead {
                targetBranchID = node.branchID
            } else if let existingBranch = existingContinuationBranch(for: node.turnID, excluding: node.branchID) {
                targetBranchID = existingBranch.id
            } else {
                let newBranch = try resolver.createBranch(
                    conversationID: conversation.id,
                    from: node.branchID,
                    headTurnID: node.turnID,
                    name: "Branch \(branches.count + 1)",
                    type: .manualFork,
                    makePrimary: true
                )
                targetBranchID = newBranch.id
            }

            try resolver.setPrimaryBranch(conversationID: conversation.id, branchID: targetBranchID)
            selectedBranchID = targetBranchID
            selectedContinuationTurnID = node.turnID
            pendingContinuationBranchType = nil
            reloadTranscript()
            persistContinuationSnapshot()
            loadGraphIfVisible()
            updateCommandState()
        } catch {
            submissionError = error.localizedDescription
        }

        isResolvingNodeSelection = false
        if let queuedNodeSelection {
            self.queuedNodeSelection = nil
            selectContinuationNode(queuedNodeSelection)
        }
    }

    var selectedGraphNodes: [GraphNode] {
        guard let graph else {
            return []
        }
        return graph.nodes.filter { selectedGraphNodeIDs.contains($0.turnID) }
    }

    var canMergeSelectedNodes: Bool {
        Set(selectedGraphNodes.map(\.branchID)).count == 2
    }

    var canDeleteSelectedGraphNode: Bool {
        selectedGraphNodes.count == 1
    }

    var canDeleteSelectedBranch: Bool {
        branches.count > 1 && selectedBranch != nil
    }

    var selectionSummaryText: String {
        if selectedGraphNodes.isEmpty {
            return AppLocalization.string(
                "Select two nodes from different branches to enable merge.",
                default: "Select two nodes from different branches to enable merge."
            )
        }

        let distinctBranchCount = Set(selectedGraphNodes.map(\.branchID)).count
        return AppLocalization.format(
            "%lld node(s) selected across %lld branch(es).",
            default: "%lld node(s) selected across %lld branch(es).",
            selectedGraphNodes.count,
            distinctBranchCount
        )
    }

    func toggleGraphSelectionMode() {
        if isSelectingGraphNodes {
            resetGraphSelection()
        } else {
            isSelectingGraphNodes = true
            selectedGraphNodeIDs.removeAll()
        }
    }

    func resetGraphSelection() {
        isSelectingGraphNodes = false
        selectedGraphNodeIDs.removeAll()
    }

    func toggleGraphNodeSelection(_ nodeID: UUID) {
        guard isSelectingGraphNodes else {
            return
        }

        if selectedGraphNodeIDs.contains(nodeID) {
            selectedGraphNodeIDs.remove(nodeID)
            return
        }

        if selectedGraphNodeIDs.count >= 2 {
            selectedGraphNodeIDs.removeAll()
        }
        selectedGraphNodeIDs.insert(nodeID)
    }

    func mergeSelectedGraphNodes() {
        dismissKeyboard()
        guard selectedGraphNodes.count == 2 else {
            return
        }

        let selectedNodesByBranchID = Dictionary(
            selectedGraphNodes.map { ($0.branchID, $0) },
            uniquingKeysWith: { _, candidate in candidate }
        )
        let distinctBranchIDs = Array(selectedNodesByBranchID.keys)
        guard distinctBranchIDs.count == 2,
              let sourceNodeA = selectedNodesByBranchID[distinctBranchIDs[0]],
              let sourceNodeB = selectedNodesByBranchID[distinctBranchIDs[1]] else {
            return
        }

        let projection = DefaultConversationProjectionService(modelContext: modelContext)
        let mergeService = LocalMergeService(
            modelContext: modelContext,
            projectionService: projection,
            branchResolver: DefaultBranchResolver(modelContext: modelContext),
            conversationStore: SwiftDataConversationStore(modelContext: modelContext, deviceID: AppDevice.currentID),
            modelService: UniversalAIModelService(modelContext: modelContext)
        )

        isResolvingNodeSelection = true
        Task { @MainActor in
            defer {
                isResolvingNodeSelection = false
            }

            do {
                await Task.yield()
                let record = try await mergeService.merge(
                    conversationID: conversation.id,
                    branchAID: sourceNodeA.branchID,
                    branchBID: sourceNodeB.branchID,
                    headTurnAID: sourceNodeA.turnID,
                    headTurnBID: sourceNodeB.turnID,
                    explanation: nil
                )
                guard let mergedBranchID = record.mergedBranchID else {
                    submissionError = AppLocalization.string("Merge completed without a resulting branch.", default: "Merge completed without a resulting branch.")
                    return
                }
                selectedBranchID = mergedBranchID
                selectedContinuationTurnID = try fetchBranchHeadTurnID(branchID: mergedBranchID)
                pendingContinuationBranchType = nil
                reloadTranscript()
                persistContinuationSnapshot()
                loadGraphIfVisible()
                resetGraphSelection()
                updateCommandState()
            } catch {
                submissionError = error.localizedDescription
            }
        }
    }

    var deleteNodeConfirmationBinding: Binding<Bool> {
        Binding(
            get: { pendingGraphNodeDeletion != nil },
            set: { newValue in
                if !newValue {
                    cancelDeleteSelectedNode()
                }
            }
        )
    }

    func requestDeleteSelectedNode() {
        dismissKeyboard()
        guard selectedGraphNodes.count == 1, let node = selectedGraphNodes.first else {
            return
        }
        pendingGraphNodeDeletion = node
    }

    func cancelDeleteSelectedNode() {
        pendingGraphNodeDeletion = nil
    }

    func confirmDeleteSelectedNode(_ node: GraphNode) {
        let deletionService = ConversationDeletionService(modelContext: modelContext)
        do {
            let newHeadTurnID = try deletionService.deleteNode(
                conversationID: conversation.id,
                branchID: node.branchID,
                turnID: node.turnID
            )
            if selectedBranchID == node.branchID {
                selectedContinuationTurnID = newHeadTurnID
                pendingContinuationBranchType = nil
            }
            loadGraphIfVisible()
            reloadTranscript()
            persistContinuationSnapshot()
            resetGraphSelection()
        } catch {
            submissionError = error.localizedDescription
        }
        cancelDeleteSelectedNode()
    }
}
