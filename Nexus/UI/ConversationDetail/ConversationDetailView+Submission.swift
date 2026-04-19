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
    func submitTurn() {
        if isDraftConversation {
            let message = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !message.isEmpty || pendingAttachments.isEmpty == false else {
                return
            }
            submissionError = nil
            onCommitDraftConversation?(message, pendingAttachments)
            composerText = ""
            pendingAttachments = []
            return
        }

        synchronizeSelectedBranch()
        guard canSubmitMessage else {
            Self.logger.debug("submitTurn skipped conversation=\(conversation.id.uuidString, privacy: .public) reason=cannot-submit")
            return
        }

        guard let branch = selectedBranch else {
            return
        }

        let message = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachments = pendingAttachments
        guard !message.isEmpty || attachments.isEmpty == false else {
            Self.logger.debug("submitTurn skipped conversation=\(conversation.id.uuidString, privacy: .public) reason=empty-message")
            return
        }

        Self.logger.info("submitTurn begin conversation=\(conversation.id.uuidString, privacy: .public) branch=\(branch.id.uuidString, privacy: .public) continuationTurn=\(selectedContinuationTurnID?.uuidString ?? "nil", privacy: .public) chars=\(message.count, privacy: .public)")
        composerText = ""
        pendingAttachments = []
        startSubmission(
            sourceBranch: branch,
            message: message,
            attachments: attachments,
            restoreComposerOnFailure: true
        )
    }

    func startSubmission(
        sourceBranch: Branch,
        message: String,
        attachments: [ConversationAttachment],
        restoreComposerOnFailure: Bool
    ) {
        let transcriptWasEmpty = transcript.isEmpty

        submissionError = nil
        isSubmitting = true
        currentThinkingText = nil
        showsThinkingWidget = true
        isThinkingWidgetExpanded = true
        hasStartedAssistantResponse = false
        thinkingWidgetHideTask?.cancel()
#if os(iOS)
        dismissKeyboard()
#endif
        updateCommandState()

        if transcriptWasEmpty, resolvedChatNamingMode == .afterFirstMessage {
            startAutomaticTitleGenerationFromFirstMessage(message)
        }

        submissionTask = Task { @MainActor in
            await Task.yield()
            let store = SwiftDataConversationStore(modelContext: modelContext, deviceID: AppDevice.currentID)
            let projection = DefaultConversationProjectionService(modelContext: modelContext)
            let resolver = DefaultBranchResolver(modelContext: modelContext)
            let modelService = UniversalAIModelService(modelContext: modelContext)
            let activeDescriptor = try? modelService.activeProviderDescriptor()
            let engine = LocalConversationEngine(
                modelContext: modelContext,
                store: store,
                projectionService: projection,
                router: LocalAgentRouter(),
                planner: LocalAgentPlanner(modelContext: modelContext),
                toolExecutor: NoOpToolExecutor(),
                summarizer: LocalCheckpointSummarizer(store: store, modelContext: modelContext),
                modelService: modelService
            )

            do {
                let destinationBranchID: UUID
                if let continuationTurnID = selectedContinuationTurnID,
                   continuationTurnID != sourceBranch.headTurnID {
                    if let existingBranch = existingContinuationBranch(for: continuationTurnID, excluding: sourceBranch.id) {
                        try resolver.setPrimaryBranch(conversationID: conversation.id, branchID: existingBranch.id)
                        destinationBranchID = existingBranch.id
                    } else {
                        let branchName = AppLocalization.defaultBranchName(number: branches.count + 1)
                        let branchType = pendingContinuationBranchType ?? .manualFork
                        let fork = try resolver.createBranch(
                            conversationID: conversation.id,
                            from: sourceBranch.id,
                            headTurnID: continuationTurnID,
                            name: branchName,
                            type: branchType,
                            makePrimary: true
                        )
                        destinationBranchID = fork.id
                    }
                } else if pendingContinuationBranchType != nil, sourceBranch.headTurnID != nil {
                    let branchName = AppLocalization.defaultBranchName(number: branches.count + 1)
                    let branchType = pendingContinuationBranchType ?? .manualFork
                    let fork = try resolver.createBranch(
                        conversationID: conversation.id,
                        from: sourceBranch.id,
                        headTurnID: nil,
                        name: branchName,
                        type: branchType,
                        makePrimary: true,
                        allowEmptyHead: true
                    )
                    destinationBranchID = fork.id
                } else {
                    destinationBranchID = sourceBranch.id
                }

                Self.logger.info("submitTurn resolved destination conversation=\(conversation.id.uuidString, privacy: .public) sourceBranch=\(sourceBranch.id.uuidString, privacy: .public) destinationBranch=\(destinationBranchID.uuidString, privacy: .public)")

                selectedBranchID = destinationBranchID
                selectedContinuationTurnID = nil
                pendingContinuationBranchType = nil
                activeGenerationModelLabel = activeDescriptor.map {
                    ModelServiceSource.displayLabel(
                        forProviderLabel: $0.providerLabel,
                        modelIdentifier: $0.modelIdentifier
                    )
                }
                continuedProcessingTaskController.beginStreamingProtection(
                    conversationID: conversation.id,
                    branchID: destinationBranchID
                ) {
                    submissionTask?.cancel()
                }
                reloadTranscript()
                loadGraphIfVisible()

                let submissionResult = try await engine.submitUserMessage(
                    conversationID: conversation.id,
                    branchID: destinationBranchID,
                    text: message,
                    attachments: attachments,
                    shellCommandApprovalStore: shellCommandApprovalStore,
                    onAssistantTextUpdate: { assistantTurnID, assistantText in
                        Self.logger.debug("assistant update conversation=\(conversation.id.uuidString, privacy: .public) branch=\(destinationBranchID.uuidString, privacy: .public) assistantTurn=\(assistantTurnID.uuidString, privacy: .public) chars=\(assistantText.count, privacy: .public)")
                        selectedBranchID = destinationBranchID
                        selectedContinuationTurnID = assistantTurnID
                        pendingContinuationBranchType = nil
                        reloadTranscript()
                        publishContinuationState()
                        loadGraphIfVisible()
                        if assistantText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                            hasStartedAssistantResponse = true
                        }
                        continuedProcessingTaskController.updateStreamingProgress(
                            conversationID: conversation.id,
                            branchID: destinationBranchID,
                            receivedCharacterCount: assistantText.count,
                            thinkingCharacterCount: currentThinkingText?.count ?? 0,
                            hasAssistantText: hasStartedAssistantResponse
                        )
                    },
                    onThinkingUpdate: { thinkingText in
                        Self.logger.debug("thinking update conversation=\(conversation.id.uuidString, privacy: .public) branch=\(destinationBranchID.uuidString, privacy: .public) hasThinking=\((thinkingText?.isEmpty == false), privacy: .public)")
                        currentThinkingText = thinkingText
                        publishContinuationState()
                        continuedProcessingTaskController.updateStreamingProgress(
                            conversationID: conversation.id,
                            branchID: destinationBranchID,
                            receivedCharacterCount: 0,
                            thinkingCharacterCount: thinkingText?.count ?? 0,
                            hasAssistantText: hasStartedAssistantResponse
                        )
                        guard hasStartedAssistantResponse == false else {
                            return
                        }
                        if let thinkingText,
                           thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                            if showsThinkingWidget == false {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    showsThinkingWidget = true
                                }
                            }
                            if isThinkingWidgetExpanded == false {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    isThinkingWidgetExpanded = true
                                }
                            }
                        } else if isThinkingWidgetExpanded {
                            withAnimation(.easeInOut(duration: 0.18)) {
                                isThinkingWidgetExpanded = false
                            }
                        }
                    }
                )
                isSubmitting = false
                submissionTask = nil
                activeGenerationModelLabel = nil
                selectedBranchID = destinationBranchID
                selectedContinuationTurnID = try? fetchBranchHeadTurnID(branchID: destinationBranchID)
                pendingContinuationBranchType = nil
                reloadTranscript()
                loadGraphIfVisible()
#if os(macOS)
                isComposerFocused = true
#endif
                let completedAssistantText = persistedTurnDisplayText(turnID: submissionResult.assistantTurnID)
                handleCompletedRound(
                    userMessage: message,
                    userTurnID: submissionResult.userTurnID,
                    assistantTurnID: submissionResult.assistantTurnID,
                    shouldGenerateInitialTitleAfterResponse: transcriptWasEmpty && resolvedChatNamingMode == .afterFirstResponse
                )
                continuedProcessingTaskController.finishStreamingProtection(
                    conversationID: conversation.id,
                    branchID: destinationBranchID,
                    success: true,
                    conversationTitle: conversation.title,
                    replyMarkdown: completedAssistantText
                )
                updateCommandState()
                scheduleResponseRatingChecks(
                    userMessage: message,
                    assistantTurnID: submissionResult.assistantTurnID,
                    branchID: destinationBranchID
                )
                Self.logger.info("submitTurn success conversation=\(conversation.id.uuidString, privacy: .public) destinationBranch=\(destinationBranchID.uuidString, privacy: .public) finalTurn=\(selectedContinuationTurnID?.uuidString ?? "nil", privacy: .public)")
            } catch {
                continuedProcessingTaskController.finishStreamingProtection(
                    conversationID: conversation.id,
                    branchID: selectedBranchID ?? sourceBranch.id,
                    success: false
                )
                isSubmitting = false
                submissionTask = nil
                activeGenerationModelLabel = nil
                if error is CancellationError {
                    submissionError = nil
                    if AppLocalization.isThinkingStoppedText(currentThinkingText ?? "") == false {
                        animateThinkingWidgetHide()
                    }
                } else {
                    animateThinkingWidgetHide()
                    if restoreComposerOnFailure, composerText.isEmpty {
                        composerText = message
                    }
                    if restoreComposerOnFailure, pendingAttachments.isEmpty {
                        pendingAttachments = attachments
                    }
                    submissionError = error.localizedDescription
                }
                pendingContinuationBranchType = nil
                reloadTranscript()
                loadGraphIfVisible()
#if os(macOS)
                isComposerFocused = true
#endif
                updateCommandState()
                Self.logger.error("submitTurn failed conversation=\(conversation.id.uuidString, privacy: .public) branch=\(sourceBranch.id.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func stopGenerating() {
        thinkingWidgetHideTask?.cancel()
        submissionTask?.cancel()
        isSubmitting = false
        submissionTask = nil
        activeGenerationModelLabel = nil
        if let interruptedTurn = transcript.last(where: {
            $0.role == .assistant && ($0.status == .pending || $0.status == .generating)
        }) {
            let store = SwiftDataConversationStore(modelContext: modelContext, deviceID: AppDevice.currentID)
            try? store.replaceTurnContent(
                turnID: interruptedTurn.id,
                text: AppLocalization.thinkingStoppedToken,
                status: .interrupted
            )
            currentThinkingText = AppLocalization.thinkingStoppedLabel
            showsThinkingWidget = true
            isThinkingWidgetExpanded = true
            reloadTranscript()
        }
        publishContinuationState()
        updateCommandState()
        if let selectedBranchID {
            continuedProcessingTaskController.finishStreamingProtection(
                conversationID: conversation.id,
                branchID: selectedBranchID,
                success: false
            )
        }
    }

    func performComposerPrimaryAction() {
        if isSubmitting {
            stopGenerating()
        } else {
            submitTurn()
        }
    }
}
