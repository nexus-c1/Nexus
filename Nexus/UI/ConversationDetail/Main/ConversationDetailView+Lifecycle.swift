import SwiftUI

extension ConversationDetailView {
    func autoSubmitPendingInitialSubmissionIfNeeded() async {
        guard isDraftConversation == false else {
            return
        }
        guard let pendingInitialSubmission,
              pendingInitialSubmission.conversationID == conversation.id else {
            return
        }
        guard composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        composerText = pendingInitialSubmission.message
        pendingAttachments = pendingInitialSubmission.attachments
        onConsumePendingInitialSubmission()
        await Task.yield()
        submitTurn()
    }

    func syncOnDeviceModelsComposerState() {
        localRuntimeResidencyController.composerStateDidChange(
            conversationID: conversation.id,
            isFocused: isComposerFocused,
            hasDraftText: composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
            modelContext: modelContext
        )
    }

    func syncOnDeviceModelsGenerationState() {
        localRuntimeResidencyController.generationStateDidChange(
            conversationID: conversation.id,
            isGenerating: isSubmitting,
            modelContext: modelContext
        )
    }

    func refreshStreamingStateFromController() {
        let active = continuedProcessingTaskController.isStreaming(
            conversationID: conversation.id,
            branchID: selectedBranchID
        )
        guard isSubmitting != active else {
            return
        }
        isSubmitting = active
    }

    func handleDetailDisappear() {
        tearDownDetailState()
        if isDraftConversation == false && shouldPreserveGenerationDuringTeardown == false {
            localRuntimeResidencyController.conversationDidDisappear(conversation.id, modelContext: modelContext)
        }
    }

    func handleDetailAppear() {
        updateCommandState()
        guard isDraftConversation == false else {
            return
        }
        refreshStreamingStateFromController()
        applyLatestLiveSnapshotIfNeeded()
        handleIncomingStopRequestIfNeeded()
        refreshSyncedThinkingState()
        autoExpandThinkingWidgetIfNeeded()
        localRuntimeResidencyController.conversationDidAppear(conversation.id, modelContext: modelContext)
        localRuntimeResidencyController.scenePhaseDidChange(scenePhase, modelContext: modelContext)
        syncOnDeviceModelsComposerState()
        syncOnDeviceModelsGenerationState()
    }
}
