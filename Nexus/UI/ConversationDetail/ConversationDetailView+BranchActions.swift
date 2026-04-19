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
    func forkBranch() {
        dismissKeyboard()
        guard let branch = selectedBranch else {
            return
        }

        let resolver = DefaultBranchResolver(modelContext: modelContext)
        do {
            let fork = try resolver.createBranch(
                conversationID: conversation.id,
                from: branch.id,
                headTurnID: selectedContinuationTurnID ?? branch.headTurnID,
                name: nil,
                type: .manualFork,
                makePrimary: false
            )
            selectedBranchID = fork.id
            selectedContinuationTurnID = fork.headTurnID
            pendingContinuationBranchType = nil
            loadGraphIfVisible()
        } catch {
            assertionFailure(error.localizedDescription)
        }
    }

    func deleteSelectedBranch() {
        dismissKeyboard()
        guard let branch = selectedBranch else {
            isShowingDeleteBranchConfirmation = false
            return
        }

        let deletionService = ConversationDeletionService(modelContext: modelContext)
        do {
            let replacementBranchID = try deletionService.deleteBranch(
                conversationID: conversation.id,
                branchID: branch.id
            )
            selectedBranchID = replacementBranchID
            selectedContinuationTurnID = try fetchBranchHeadTurnID(branchID: replacementBranchID)
            pendingContinuationBranchType = nil
            reloadTranscript()
            loadGraphIfVisible()
            persistContinuationSnapshot()
        } catch {
            submissionError = error.localizedDescription
        }
        isShowingDeleteBranchConfirmation = false
    }

    func continuationTurnIDIsValid(_ turnID: UUID, for branch: Branch) -> Bool {
        let projection = DefaultConversationProjectionService(modelContext: modelContext)
        return (try? projection.projectTranscript(
            conversationID: conversation.id,
            branchID: branch.id,
            headTurnID: turnID
        )) != nil
    }

    func existingContinuationBranch(for turnID: UUID, excluding branchID: UUID) -> Branch? {
        branches.first {
            $0.id != branchID &&
            $0.headTurnID == turnID &&
            $0.type != .mergeResult
        }
    }

    func fetchBranchHeadTurnID(branchID: UUID) throws -> UUID? {
        let conversationID = conversation.id
        let descriptor = FetchDescriptor<Branch>(
            predicate: #Predicate { $0.id == branchID && $0.conversationID == conversationID }
        )
        return try modelContext.fetch(descriptor).first?.headTurnID
    }

    func persistedTurnDisplayText(turnID: UUID) -> String? {
        let turn = allTurns.first { $0.id == turnID && $0.conversationID == conversation.id }
        let descriptor = FetchDescriptor<MessagePart>(
            predicate: #Predicate { $0.turnID == turnID },
            sortBy: [SortDescriptor(\.ordinal, order: .forward)]
        )

        func sanitized(_ value: String?) -> String? {
            guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), trimmed.isEmpty == false else {
                return nil
            }
            if AppLocalization.isThinkingPlaceholderText(trimmed) {
                return nil
            }
            if AppLocalization.isThinkingStoppedText(trimmed) {
                return AppLocalization.thinkingStoppedLabel
            }
            return trimmed
        }

        guard let parts = try? modelContext.fetch(descriptor) else {
            return sanitized(turn?.contentPreview)
        }

        let text = parts
            .compactMap(\.text)
            .joined()

        if let text = sanitized(text) {
            return text
        }

        if turn?.status == .failed {
            return AppLocalization.generationFailedLabel
        }

        return sanitized(turn?.contentPreview)
    }

    func followPeer(_ snapshot: PeerLiveSnapshot) {
        guard let branch = branches.first(where: { $0.id == snapshot.route.branchID }) else {
            return
        }

        selectedBranchID = branch.id
        if let turnID = snapshot.route.turnID, continuationTurnIDIsValid(turnID, for: branch) {
            selectedContinuationTurnID = turnID
        } else {
            selectedContinuationTurnID = branch.headTurnID
        }
        pendingContinuationBranchType = nil
    }

    func applyLatestLiveSnapshotIfNeeded() {
        guard let snapshot = latestLiveSnapshot else {
            lastAppliedLiveSnapshotSignature = ""
            return
        }

        let signature = latestLiveSnapshotSignature
        guard signature != lastAppliedLiveSnapshotSignature else {
            return
        }

        let importService = NearbyConversationImportService(modelContext: modelContext)
        do {
            _ = try importService.upsertConversation(from: snapshot)
            lastAppliedLiveSnapshotSignature = signature
            if selectedBranchID == nil || selectedBranchID == snapshot.route.branchID {
                selectedBranchID = snapshot.route.branchID
                selectedContinuationTurnID = snapshot.route.turnID
                pendingContinuationBranchType = nil
            }
            reloadTranscript()
            loadGraphIfVisible()
            persistContinuationSnapshot()
            Self.logger.debug("applied live snapshot conversation=\(conversation.id.uuidString, privacy: .public) branch=\(snapshot.route.branchID.uuidString, privacy: .public) turn=\(snapshot.route.turnID?.uuidString ?? "nil", privacy: .public)")
        } catch {
            Self.logger.error("failed applying live snapshot conversation=\(conversation.id.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
        }
    }

    func handleIncomingStopRequestIfNeeded() {
        guard let stopRoute = nearbyLiveStateService.incomingStopRoute,
              stopRoute.conversationID == conversation.id else {
            return
        }

        guard selectedBranchID == nil || stopRoute.branchID == selectedBranchID else {
            return
        }

        Self.logger.debug("handling incoming stop request conversation=\(conversation.id.uuidString, privacy: .public) branch=\(stopRoute.branchID.uuidString, privacy: .public)")
        stopGenerating()
        nearbyLiveStateService.consumeIncomingStopRequest(
            for: conversation.id,
            branchID: stopRoute.branchID
        )
    }

    func startAutomaticTitleGenerationFromFirstMessage(_ message: String) {
        guard conversation.title == AppLocalization.defaultConversationTitle else {
            return
        }

        titleGenerationTask?.cancel()
        titleGenerationTask = Task { @MainActor in
            let titleService = ConversationTitleService(modelContext: modelContext)
            do {
                let generatedTitle = try await titleService.generateTitleFromFirstMessage(message)
                guard Task.isCancelled == false else {
                    return
                }
                try titleService.renameConversation(conversation, to: generatedTitle)
                publishContinuationState()
            } catch {
                Self.logger.error("automatic first-message title generation failed conversation=\(conversation.id.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func handleCompletedRound(
        userMessage: String,
        userTurnID: UUID,
        assistantTurnID: UUID,
        shouldGenerateInitialTitleAfterResponse: Bool
    ) {
        titleReviewTask?.cancel()
        titleReviewTask = Task { @MainActor in
            let titleService = ConversationTitleService(modelContext: modelContext)

            if shouldGenerateInitialTitleAfterResponse,
               conversation.title == AppLocalization.defaultConversationTitle,
               let assistantText = transcript.first(where: { $0.id == assistantTurnID })?.displayText,
               assistantText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                do {
                    let generatedTitle = try await titleService.generateTitleFromFirstExchange(
                        question: userMessage,
                        answer: assistantText
                    )
                    guard Task.isCancelled == false else {
                        return
                    }
                    try titleService.renameConversation(conversation, to: generatedTitle)
                    publishContinuationState()
                } catch {
                    Self.logger.error("automatic first-response title generation failed conversation=\(conversation.id.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
                }
            }

            guard periodicChatNamingEnabled else {
                return
            }

            let currentCount = conversation.autoRenameTurnCount ?? 0
            let nextCount = currentCount + 1
            let threshold = periodicChatNamingThreshold
            conversation.autoRenameTurnCount = nextCount >= threshold ? 0 : nextCount
            conversation.updatedAt = .now
            try? modelContext.save()

            guard nextCount >= threshold else {
                return
            }

            do {
                let generatedTitle = try await titleService.generateReviewTitle(from: transcript)
                guard Task.isCancelled == false else {
                    return
                }
                guard generatedTitle.caseInsensitiveCompare(conversation.title) != .orderedSame else {
                    return
                }
                if autoApprovePeriodicTitleReview {
                    try titleService.renameConversation(conversation, to: generatedTitle)
                    publishContinuationState()
                    return
                }
                periodicRenameInterval = threshold
                suggestedTitleDraft = generatedTitle
                customSuggestedTitle = generatedTitle
                isShowingTitleReview = true
            } catch {
                Self.logger.error("periodic title review failed conversation=\(conversation.id.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            }
        }

        guard nodeNamingEnabled else {
            return
        }

        nodeNamingTask?.cancel()
        nodeNamingTask = Task { @MainActor in
            let namingService = ConversationNodeNamingService(modelContext: modelContext)

            do {
                let userNodeTitle = try await namingService.generateNodeTitle(role: .user, text: userMessage)
                guard Task.isCancelled == false else {
                    return
                }
                try namingService.renameTurnPreview(turnID: userTurnID, to: userNodeTitle)
            } catch {
                Self.logger.error("node naming failed for user turn conversation=\(conversation.id.uuidString, privacy: .public) turn=\(userTurnID.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            }

            guard let assistantText = transcript.first(where: { $0.id == assistantTurnID })?.displayText,
                  assistantText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
                return
            }

            do {
                let assistantNodeTitle = try await namingService.generateNodeTitle(role: .assistant, text: assistantText)
                guard Task.isCancelled == false else {
                    return
                }
                try namingService.renameTurnPreview(turnID: assistantTurnID, to: assistantNodeTitle)
                reloadTranscript()
                loadGraphIfVisible()
            } catch {
                Self.logger.error("node naming failed for assistant turn conversation=\(conversation.id.uuidString, privacy: .public) turn=\(assistantTurnID.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func dismissTitleReview() {
        isShowingTitleReview = false
        suggestedTitleDraft = ""
        customSuggestedTitle = ""
    }

    func acceptSuggestedTitle() {
        applySuggestedTitle(suggestedTitleDraft)
    }

    func acceptCustomSuggestedTitle() {
        applySuggestedTitle(customSuggestedTitle)
    }

    func applySuggestedTitle(_ title: String) {
        let titleService = ConversationTitleService(modelContext: modelContext)
        do {
            try titleService.renameConversation(conversation, to: title)
            publishContinuationState()
        } catch {
            submissionError = error.localizedDescription
        }
        dismissTitleReview()
    }

    var canSubmitMessage: Bool {
        (!composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pendingAttachments.isEmpty == false) &&
        (selectedBranch != nil || isDraftConversation) &&
        !isSubmitting
    }

    func updateCommandState() {
        conversationCommandController.updateDetailState(
            canOpenMap: branches.isEmpty == false,
            canForkBranch: selectedBranch != nil,
            canSendMessage: canSubmitMessage
        )
    }

    func dismissKeyboard() {
        isComposerFocused = false
    }

    func tearDownDetailState() {
        guard isDraftConversation == false else {
            return
        }

        if continuedProcessingTaskController.shouldPreserveActiveGenerationDuringTeardown(
            conversationID: conversation.id,
            branchID: selectedBranchID,
            scenePhase: scenePhase
        ) {
            Self.logger.info("detail teardown preserved active generation conversation=\(conversation.id.uuidString, privacy: .public) branch=\(selectedBranchID?.uuidString ?? "nil", privacy: .public) phase=\(String(describing: scenePhase), privacy: .public)")
            return
        }

        submissionTask?.cancel()
        submissionTask = nil
        titleGenerationTask?.cancel()
        titleGenerationTask = nil
        titleReviewTask?.cancel()
        titleReviewTask = nil
        nodeNamingTask?.cancel()
        nodeNamingTask = nil
        transcriptScrollTask?.cancel()
        transcriptScrollTask = nil
        thinkingWidgetHideTask?.cancel()
        thinkingWidgetHideTask = nil
        activeGenerationModelLabel = nil
        updateCommandState()

        guard conversationSessionController.currentRoute?.conversationID == conversation.id else {
            return
        }

        conversationSessionController.updateCurrentRoute(nil)
        nearbyLiveStateService.updateLocalRoute(nil, title: nil, isGenerating: false, transcript: [], thinkingText: nil)
    }

    var isCompactMapLayout: Bool {
#if os(iOS)
        horizontalSizeClass == .compact
#else
        false
#endif
    }

    var showsInlineTransferMenu: Bool {
#if os(iOS)
        horizontalSizeClass == .compact
#else
        false
#endif
    }

    @ViewBuilder
    func actionButton(
        systemImage: String,
        tint: Color,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
        }
        .buttonStyle(.plain)
        .help(helpText)
        .modifier(CircularGlassButtonModifier(tint: tint))
    }
}

struct BubbleRetryContext {
    let message: String
    let continuationTurnID: UUID?
    let continuationBranchType: BranchType
}
