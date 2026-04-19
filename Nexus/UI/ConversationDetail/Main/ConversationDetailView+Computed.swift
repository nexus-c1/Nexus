import SwiftUI

extension ConversationDetailView {
    var taskKey: String {
        conversation.id.uuidString
    }

    var isDraftConversation: Bool {
        onCommitDraftConversation != nil
    }

    var shouldShowDetailHeader: Bool {
#if os(macOS)
        false
#else
        isCompactDetailLayout == false
#endif
    }

    var effectiveProjectDetail: Project? {
        draftProject ?? conversationProjectDetail
    }

    var pendingInitialSubmissionTaskKey: String {
        guard let pendingInitialSubmission,
              pendingInitialSubmission.conversationID == conversation.id else {
            return "none"
        }
        return pendingInitialSubmission.taskKey
    }

    var sharedExportProgressTitle: String {
        AppLocalization.string("Exporting Image…", default: "Exporting Image…")
    }

    var sharedExportProgressMessage: String {
        AppLocalization.string("Rendering the current chat as a shareable image.", default: "Rendering the current chat as a shareable image.")
    }

    var branches: [Branch] {
        guard isDraftConversation == false else {
            return []
        }
        return allBranches
            .filter { $0.conversationID == conversation.id }
            .sorted {
                if $0.isPrimary != $1.isPrimary {
                    return $0.isPrimary && !$1.isPrimary
                }
                return $0.updatedAt > $1.updatedAt
            }
    }

    var selectedBranch: Branch? {
        if let selectedBranchID {
            return branches.first { $0.id == selectedBranchID }
        }
        return primaryBranch
    }

    var primaryBranch: Branch? {
        branches.first(where: { $0.isPrimary }) ?? branches.first(where: { $0.id == conversation.primaryBranchID }) ?? branches.first
    }

    var liveSnapshots: [PeerLiveSnapshot] {
        guard isDraftConversation == false else {
            return []
        }
        return nearbyLiveStateService.snapshots(for: conversation.id)
    }

    var latestLiveSnapshot: PeerLiveSnapshot? {
        liveSnapshots.first
    }

    var selectedBranchLiveSnapshot: PeerLiveSnapshot? {
        guard let selectedBranchID else {
            return latestLiveSnapshot
        }
        return liveSnapshots.first { $0.route.branchID == selectedBranchID } ?? latestLiveSnapshot
    }

    var latestLiveSnapshotSignature: String {
        guard let snapshot = latestLiveSnapshot else {
            return "none"
        }

        let transcriptSignature = snapshot.transcript
            .map {
                let text = $0.parts
                    .sorted { $0.ordinal < $1.ordinal }
                    .compactMap(\.text)
                    .joined()
                return "\($0.id.uuidString):\($0.status.rawValue):\(text)"
            }
            .joined(separator: "|")
        return [
            snapshot.deviceID,
            snapshot.route.branchID.uuidString,
            snapshot.route.turnID?.uuidString ?? "nil",
            String(snapshot.updatedAt.timeIntervalSinceReferenceDate),
            String(snapshot.isGenerating),
            snapshot.thinkingText ?? "",
            transcriptSignature
        ].joined(separator: "#")
    }

    var selectedBranchTurns: [Turn] {
        guard let branchID = selectedBranch?.id else {
            return []
        }
        return allTurns
            .filter { $0.conversationID == conversation.id && $0.branchID == branchID }
            .sorted { $0.createdAt < $1.createdAt }
    }

    var selectedBranchGenerationRuns: [GenerationRun] {
        let turnIDs = Set(selectedBranchTurns.map(\.id))
        guard turnIDs.isEmpty == false else {
            return []
        }

        return allGenerationRuns
            .filter { turnIDs.contains($0.turnID) }
            .sorted { lhs, rhs in
                if lhs.startedAt != rhs.startedAt {
                    return lhs.startedAt > rhs.startedAt
                }
                return lhs.id.uuidString > rhs.id.uuidString
            }
    }

    var displayedGenerationRun: GenerationRun? {
        if let selectedContinuationTurnID,
           let continuationTurn = selectedBranchTurns.first(where: { $0.id == selectedContinuationTurnID }),
           let generationRunID = continuationTurn.generationRunID,
           let matchingRun = selectedBranchGenerationRuns.first(where: { $0.id == generationRunID }) {
            return matchingRun
        }

        return selectedBranchGenerationRuns.first(where: { $0.endedAt == nil }) ?? selectedBranchGenerationRuns.first
    }

    var displayedGenerationModelLabel: String? {
        if let displayedGenerationRun {
            return ModelServiceSource.displayLabel(
                forProviderLabel: displayedGenerationRun.modelProvider,
                modelIdentifier: displayedGenerationRun.modelIdentifier
            )
        }
        if let snapshot = localRuntimeResidencySnapshot,
           let modelDisplayName = snapshot.modelDisplayName,
           modelDisplayName.isEmpty == false {
            return modelDisplayName
        }
        return activeGenerationModelLabel
    }

    var localRuntimeResidencySnapshot: OnDeviceModelResidencySnapshot? {
        guard let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings(),
              settings.activeSource == .onDeviceModels else {
            return nil
        }
        return localRuntimeResidencyController.snapshot
    }

    var shouldShowOnDeviceModelsMemoryChart: Bool {
        guard localRuntimeMemoryChartEnabled, isSubmitting else {
            return false
        }
        guard let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings() else {
            return false
        }
        return settings.activeSource == .onDeviceModels
    }

    var displayedToolCallItems: [AgentToolCallDisplayItem] {
        guard let displayedGenerationRun else {
            return []
        }

        let resultsByToolCallID = Dictionary(
            allToolResults.map { ($0.toolCallID, $0) },
            uniquingKeysWith: { _, candidate in candidate }
        )
        return allToolCalls
            .filter { $0.generationRunID == displayedGenerationRun.id }
            .sorted { $0.invokedAt < $1.invokedAt }
            .compactMap { toolCall in
                let result = resultsByToolCallID[toolCall.id]
                let item = AgentToolCallDisplayItem(
                    id: toolCall.id,
                    title: displayTitle(for: toolCall.toolName),
                    statusLabel: displayStatusLabel(for: toolCall.status),
                    detail: displayDetail(for: toolCall, result: result),
                    isRunning: toolCall.status == .running,
                    symbolName: displaySymbolName(for: toolCall.toolName),
                    metrics: displayMetrics(for: toolCall, result: result),
                    linkedFiles: displayLinkedFiles(for: toolCall, result: result)
                )
                if AgentToolName.resolve(toolCall.toolName) == .workspaceFileLink,
                   item.linkedFiles.isEmpty {
                    return nil
                }
                return item
            }
    }

    var toolCallStatusSignature: String {
        displayedToolCallItems
            .map { "\($0.id.uuidString):\($0.statusLabel)" }
            .joined(separator: "|")
    }

    var resolvedChatNamingMode: ChatNamingMode {
        guard let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings() else {
            return .afterFirstMessage
        }
        return ChatNamingMode(rawValue: settings.chatNamingModeRawValue ?? "") ?? .afterFirstMessage
    }

    var periodicChatNamingEnabled: Bool {
        guard let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings() else {
            return false
        }
        return settings.periodicChatNamingEnabled ?? false
    }

    var autoApprovePeriodicTitleReview: Bool {
        guard let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings() else {
            return false
        }
        return settings.autoApprovePeriodicChatRename ?? false
    }

    var periodicChatNamingThreshold: Int {
        guard let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings() else {
            return 5
        }
        return max(settings.periodicChatNamingInterval ?? 5, 2)
    }

    var nodeNamingEnabled: Bool {
        guard let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings() else {
            return false
        }
        return settings.nodeNamingEnabled ?? false
    }

    var effectiveThinkingText: String? {
        if let currentThinkingText,
           currentThinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return currentThinkingText
        }
        if let persistedThinkingText = displayedGenerationRun?.capturedThinkingText,
           persistedThinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return persistedThinkingText
        }
        guard isSubmitting == false else {
            return currentThinkingText
        }
        return selectedBranchLiveSnapshot?.thinkingText
    }

    var shouldDisplayThinkingWidget: Bool {
        if showsThinkingWidget {
            return true
        }
        if localRuntimeResidencySnapshot?.isLoading == true {
            return true
        }
        if isSubmitting {
            return true
        }
        if let persistedThinkingText = displayedGenerationRun?.capturedThinkingText,
           persistedThinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return true
        }
        guard isSubmitting == false,
              let snapshot = selectedBranchLiveSnapshot else {
            return false
        }
        if let thinkingText = snapshot.thinkingText,
           thinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return true
        }
        return snapshot.isGenerating && snapshot.route.branchID == (selectedBranchID ?? snapshot.route.branchID)
    }

    var shouldAutoExpandThinkingWidget: Bool {
        if localRuntimeResidencySnapshot?.isLoading == true {
            return true
        }
        if isSubmitting {
            return true
        }
        if displayedToolCallItems.contains(where: \.isRunning) {
            return true
        }
        if let effectiveThinkingText,
           effectiveThinkingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return true
        }
        return selectedBranchLiveSnapshot?.isGenerating == true
    }

    var activeContinuationLabel: String {
        guard let selectedBranch else {
            return AppLocalization.noBranchSelected
        }
        if let selectedContinuationTurnID,
           let turn = transcript.first(where: { $0.id == selectedContinuationTurnID }) {
            return AppLocalization.format("Continuing from: %@", default: "Continuing from: %@", turn.displayText)
        }
        return AppLocalization.format("Active branch: %@", default: "Active branch: %@", selectedBranch.displayName)
    }

    var shouldPreserveGenerationDuringTeardown: Bool {
        continuedProcessingTaskController.shouldPreserveActiveGenerationDuringTeardown(
            conversationID: conversation.id,
            branchID: selectedBranchID,
            scenePhase: scenePhase
        )
    }

    var continuationFullText: String? {
        guard let selectedContinuationTurnID,
              let turn = transcript.first(where: { $0.id == selectedContinuationTurnID }) else {
            return nil
        }
        return turn.displayText
    }

    var continuationInformationText: String? {
        var sections: [String] = []

        if let continuationFullText, continuationFullText.isEmpty == false {
            sections.append(continuationFullText)
        }

        if let selectedBranch {
            sections.append("\(selectedBranch.displayName) • \(selectedBranch.type.displayName)")
        }

        guard sections.isEmpty == false else {
            return nil
        }

        return sections.joined(separator: "\n\n")
    }
}
