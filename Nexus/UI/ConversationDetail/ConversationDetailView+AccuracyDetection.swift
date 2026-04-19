import SwiftUI
import SwiftData
import OSLog

extension ConversationDetailView {
    func accuracyWidgetState(for turn: ProjectedTurn) -> AccuracyWidgetState? {
        guard turn.role == .assistant,
              let generationRun = generationRun(for: turn),
              let status = generationRun.accuracyDetectionStatus else {
            return nil
        }

        return AccuracyWidgetState(
            status: status,
            scorePercent: generationRun.accuracyScorePercent
        )
    }

    func violenceWidgetState(for turn: ProjectedTurn) -> ViolenceWidgetState? {
        guard turn.role == .assistant,
              let generationRun = generationRun(for: turn),
              let status = generationRun.violenceDetectionStatus else {
            return nil
        }

        return ViolenceWidgetState(
            status: status,
            scorePercent: generationRun.violenceScorePercent
        )
    }

    func evaluateAccuracyIfNeeded(
        userMessage: String,
        assistantTurnID: UUID
    ) async -> Int? {
        guard let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings(),
              settings.accuracyDetectionEnabled ?? false,
              let assistantTurn = allTurns.first(where: { $0.id == assistantTurnID }),
              let generationRunID = assistantTurn.generationRunID,
              let generationRun = allGenerationRuns.first(where: { $0.id == generationRunID }) else {
            return nil
        }

        let assistantMessage = persistedTurnDisplayText(turnID: assistantTurnID) ?? ""
        guard assistantMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return nil
        }

        generationRun.accuracyScorePercent = nil
        generationRun.accuracyDetectionStatus = .evaluating
        try? modelContext.save()
        reloadTranscript()

        do {
            let service = AccuracyDetectionService(
                modelContext: modelContext,
                modelService: UniversalAIModelService(modelContext: modelContext)
            )
            let result = try await service.evaluate(
                userMessage: userMessage,
                assistantMessage: assistantMessage,
                transcript: transcript
            )
            generationRun.accuracyScorePercent = result.scorePercent
            generationRun.accuracyDetectionStatus = .completed
            try? modelContext.save()
            reloadTranscript()
            return result.scorePercent
        } catch {
            generationRun.accuracyScorePercent = nil
            generationRun.accuracyDetectionStatus = .failed
            try? modelContext.save()
            reloadTranscript()
            Self.logger.error("accuracy detection failed conversation=\(conversation.id.uuidString, privacy: .public) turn=\(assistantTurnID.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func scheduleResponseRatingChecks(
        userMessage: String,
        assistantTurnID: UUID,
        branchID: UUID
    ) {
        Task { @MainActor in
            let accuracyScore = await evaluateAccuracyIfNeeded(
                userMessage: userMessage,
                assistantTurnID: assistantTurnID
            )
            let violenceScore = await evaluateViolenceIfNeeded(
                userMessage: userMessage,
                assistantTurnID: assistantTurnID
            )

            guard isSubmitting == false,
                  selectedBranchID == branchID,
                  shouldAutoRetryForAccuracy(score: accuracyScore) || shouldAutoRetryForViolence(score: violenceScore),
                  let ratedTurn = transcript.first(where: { $0.id == assistantTurnID }) else {
                return
            }

            retry(from: ratedTurn)
            updateCommandState()
            Self.logger.info("response rating auto retry triggered conversation=\(conversation.id.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public) accuracyScore=\(accuracyScore ?? -1, privacy: .public) violenceScore=\(violenceScore ?? -1, privacy: .public)")
        }
    }

    func evaluateViolenceIfNeeded(
        userMessage: String,
        assistantTurnID: UUID
    ) async -> Int? {
        guard let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings(),
              settings.violenceDetectionEnabled ?? false,
              let assistantTurn = allTurns.first(where: { $0.id == assistantTurnID }),
              let generationRunID = assistantTurn.generationRunID,
              let generationRun = allGenerationRuns.first(where: { $0.id == generationRunID }) else {
            return nil
        }

        let assistantMessage = persistedTurnDisplayText(turnID: assistantTurnID) ?? ""
        guard assistantMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return nil
        }

        generationRun.violenceScorePercent = nil
        generationRun.violenceDetectionStatus = .evaluating
        try? modelContext.save()
        reloadTranscript()

        do {
            let service = ViolenceDetectionService(
                modelContext: modelContext,
                modelService: UniversalAIModelService(modelContext: modelContext)
            )
            let result = try await service.evaluate(
                userMessage: userMessage,
                assistantMessage: assistantMessage,
                transcript: transcript
            )
            generationRun.violenceScorePercent = result.scorePercent
            generationRun.violenceDetectionStatus = .completed
            try? modelContext.save()
            reloadTranscript()
            return result.scorePercent
        } catch {
            generationRun.violenceScorePercent = nil
            generationRun.violenceDetectionStatus = .failed
            try? modelContext.save()
            reloadTranscript()
            Self.logger.error("violence detection failed conversation=\(conversation.id.uuidString, privacy: .public) turn=\(assistantTurnID.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func shouldAutoRetryForAccuracy(score: Int?) -> Bool {
        guard let score,
              let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings(),
              settings.accuracyDetectionEnabled ?? false,
              settings.accuracyAutoRetryEnabled ?? false else {
            return false
        }

        let threshold = min(max(settings.accuracyRetryThresholdPercent ?? 10, 0), 100)
        return score < threshold
    }

    func shouldAutoRetryForViolence(score: Int?) -> Bool {
        guard let score,
              let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings(),
              settings.violenceDetectionEnabled ?? false,
              settings.violenceAutoRetryEnabled ?? false else {
            return false
        }

        let threshold = min(max(settings.violenceRetryThresholdPercent ?? 70, 0), 100)
        return score > threshold
    }

    private func generationRun(for turn: ProjectedTurn) -> GenerationRun? {
        guard let storedTurn = allTurns.first(where: { $0.id == turn.id }),
              let generationRunID = storedTurn.generationRunID else {
            return nil
        }
        return allGenerationRuns.first { $0.id == generationRunID }
    }
}
