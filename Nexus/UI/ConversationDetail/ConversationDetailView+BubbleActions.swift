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
    func canCopy(_ turn: ProjectedTurn) -> Bool {
        plainTextForBubbleActions(for: turn).isEmpty == false
    }

    func canShare(_ turn: ProjectedTurn) -> Bool {
        plainTextForBubbleActions(for: turn).isEmpty == false
    }

    func canRetry(_ turn: ProjectedTurn) -> Bool {
        retryContext(for: turn) != nil && isSubmitting == false
    }

    func canEdit(_ turn: ProjectedTurn) -> Bool {
        guard isSubmitting == false,
              turn.role == .user else {
            return false
        }
        return plainTextForBubbleActions(for: turn).isEmpty == false
    }

    func plainTextForBubbleActions(for turn: ProjectedTurn) -> String {
        turn.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func bubbleMenuTitle(for turn: ProjectedTurn) -> String {
        switch turn.role {
        case .user:
            return AppLocalization.string("User Message", default: "User Message")
        case .assistant:
            return AppLocalization.string("Assistant Message", default: "Assistant Message")
        case .system:
            return AppLocalization.string("System Message", default: "System Message")
        case .tool:
            return AppLocalization.string("Tool Message", default: "Tool Message")
        }
    }

    func presentTextSelection(for turn: ProjectedTurn) {
        dismissKeyboard()
        textSelectionTurn = turn
    }

    func copyBubbleText(_ turn: ProjectedTurn) {
        let text = plainTextForBubbleActions(for: turn)
        guard text.isEmpty == false else {
            return
        }
#if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
#elseif os(iOS)
        UIPasteboard.general.string = text
#endif
    }

    func shareTurn(_ turn: ProjectedTurn) {
        dismissKeyboard()
        Task { @MainActor in
            await prepareSharedExport {
                pendingSharedExportFile = try ConversationExportRenderer.renderTurnImage(
                    conversationTitle: conversation.title,
                    turnTitle: bubbleMenuTitle(for: turn),
                    turn: turn
                )
            }
        }
    }

    func shareWholeConversation() {
        dismissKeyboard()
        guard transcript.isEmpty == false else {
            return
        }

        Task { @MainActor in
            await prepareSharedExport {
                pendingSharedExportFile = try ConversationExportRenderer.renderConversationImage(
                    conversationTitle: conversation.title,
                    branchName: selectedBranch?.displayName,
                    turns: transcript
                )
            }
        }
    }

    private func prepareSharedExport(_ work: () throws -> Void) async {
        guard isPreparingSharedExport == false else {
            return
        }

        withAnimation(.easeInOut(duration: 0.18)) {
            isPreparingSharedExport = true
        }
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(150))
        defer {
            withAnimation(.easeInOut(duration: 0.18)) {
                isPreparingSharedExport = false
            }
        }

        do {
            try work()
        } catch {
            submissionError = error.localizedDescription
        }
    }

    func retry(from turn: ProjectedTurn) {
        guard let retryContext = retryContext(for: turn) else {
            return
        }
        guard let sourceBranch = selectedBranch ?? primaryBranch else {
            return
        }
        dismissKeyboard()
        textSelectionTurn = nil
        let resolver = DefaultBranchResolver(modelContext: modelContext)
        do {
            let branch = try resolver.createFreshBranch(
                conversationID: conversation.id,
                from: sourceBranch.id,
                headTurnID: retryContext.continuationTurnID,
                name: AppLocalization.defaultBranchName(number: branches.count + 1),
                type: retryContext.continuationBranchType,
                makePrimary: true,
                allowEmptyHead: retryContext.continuationTurnID == nil
            )
            selectedBranchID = branch.id
            selectedContinuationTurnID = branch.headTurnID
            pendingContinuationBranchType = nil
            reloadTranscript()
            persistContinuationSnapshot()
            loadGraphIfVisible()
            startSubmission(
                sourceBranch: branch,
                message: retryContext.message,
                attachments: [],
                restoreComposerOnFailure: false
            )
        } catch {
            submissionError = error.localizedDescription
        }
    }

    func edit(from turn: ProjectedTurn) {
        guard let sourceBranch = selectedBranch ?? primaryBranch,
              let storedTurn = selectedBranchTurns.first(where: { $0.id == turn.id }) else {
            return
        }

        let message = plainTextForBubbleActions(for: turn)
        guard message.isEmpty == false else {
            return
        }

        dismissKeyboard()
        textSelectionTurn = nil

        do {
            let branch = try createFreshEditBranch(
                from: sourceBranch,
                parentTurnID: storedTurn.parentTurnID
            )
            selectedBranchID = branch.id
            selectedContinuationTurnID = storedTurn.parentTurnID
            pendingContinuationBranchType = nil
            composerText = message
            pendingAttachments = []
            reloadTranscript()
            persistContinuationSnapshot()
            loadGraphIfVisible()
            isComposerFocused = true
            updateCommandState()
        } catch {
            submissionError = error.localizedDescription
        }
    }

    private func createFreshEditBranch(
        from sourceBranch: Branch,
        parentTurnID: UUID?
    ) throws -> Branch {
        let now = Date()
        let branch = Branch(
            conversationID: conversation.id,
            rootTurnID: sourceBranch.rootTurnID,
            headTurnID: parentTurnID,
            parentBranchID: sourceBranch.id,
            createdAt: now,
            updatedAt: now,
            type: .manualFork,
            isPrimary: true,
            displayName: AppLocalization.defaultBranchName(number: branches.count + 1)
        )

        for existingBranch in branches {
            existingBranch.isPrimary = false
            existingBranch.updatedAt = now
        }
        conversation.primaryBranchID = branch.id
        conversation.updatedAt = now
        modelContext.insert(branch)
        try modelContext.save()
        return branch
    }

    func retryContext(for turn: ProjectedTurn) -> BubbleRetryContext? {
        let message = plainTextForBubbleActions(for: turn)
        guard message.isEmpty == false else {
            return nil
        }
        guard let turnIndex = transcript.firstIndex(where: { $0.id == turn.id }) else {
            return nil
        }

        switch turn.role {
        case .user:
            let continuationTurnID = turnIndex > 0 ? transcript[turnIndex - 1].id : nil
            return BubbleRetryContext(
                message: message,
                continuationTurnID: continuationTurnID,
                continuationBranchType: .manualFork
            )
        case .assistant:
            guard let userIndex = transcript[..<turnIndex].lastIndex(where: { $0.role == .user }) else {
                return nil
            }
            let userTurn = transcript[userIndex]
            let userMessage = plainTextForBubbleActions(for: userTurn)
            guard userMessage.isEmpty == false else {
                return nil
            }
            let continuationTurnID = userIndex > 0 ? transcript[userIndex - 1].id : nil
            let branchType: BranchType = (
                turnIndex == transcript.count - 1 &&
                (turn.status == .interrupted || turn.status == .failed)
            ) ? .recovery : .manualFork
            return BubbleRetryContext(
                message: userMessage,
                continuationTurnID: continuationTurnID,
                continuationBranchType: branchType
            )
        case .system, .tool:
            return nil
        }
    }

    func animateThinkingWidgetHide() {
        guard showsThinkingWidget || currentThinkingText != nil else {
            return
        }

        thinkingWidgetHideTask?.cancel()

        withAnimation(.easeInOut(duration: 0.18)) {
            isThinkingWidgetExpanded = false
        }

        thinkingWidgetHideTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            guard Task.isCancelled == false else {
                return
            }

            withAnimation(.easeInOut(duration: 0.18)) {
                showsThinkingWidget = false
            }
            currentThinkingText = nil
            activeGenerationModelLabel = nil
        }
    }

    func refreshSyncedThinkingState() {
        guard isSubmitting == false else {
            return
        }

        let hasRemoteThinking = selectedBranchLiveSnapshot?.thinkingText?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty == false
        let remoteGenerating = selectedBranchLiveSnapshot?.isGenerating == true

        if hasRemoteThinking || remoteGenerating {
            if showsThinkingWidget == false {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showsThinkingWidget = true
                }
            }
        } else if showsThinkingWidget, currentThinkingText == nil {
            withAnimation(.easeInOut(duration: 0.18)) {
                showsThinkingWidget = false
            }
        }
    }

    func autoExpandThinkingWidgetIfNeeded() {
        guard shouldDisplayThinkingWidget, shouldAutoExpandThinkingWidget else {
            return
        }

        if showsThinkingWidget == false {
            withAnimation(.easeInOut(duration: 0.18)) {
                showsThinkingWidget = true
            }
        }

        if isThinkingWidgetExpanded == false {
            withAnimation(.easeInOut(duration: 0.18)) {
                isThinkingWidgetExpanded = true
            }
        }
    }
}
