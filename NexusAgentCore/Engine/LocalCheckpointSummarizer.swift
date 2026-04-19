import Foundation
import SwiftData

struct LocalCheckpointSummarizer: CheckpointSummarizer {
    let store: ConversationStore
    let modelContext: ModelContext
    let minimumTurns: Int
    let modelIdentifier: String

    init(
        store: ConversationStore,
        modelContext: ModelContext,
        minimumTurns: Int = 8,
        modelIdentifier: String = "local-summary-v1"
    ) {
        self.store = store
        self.modelContext = modelContext
        self.minimumTurns = minimumTurns
        self.modelIdentifier = modelIdentifier
    }

    func summarizeIfNeeded(
        conversationID: UUID,
        branchID: UUID,
        transcript: [ProjectedTurn]
    ) async throws -> String? {
        guard transcript.count >= minimumTurns, let anchorTurnID = transcript.last?.id else {
            return nil
        }

        let existing = try modelContext.fetch(
            FetchDescriptor<SummaryCheckpoint>(
                predicate: #Predicate { $0.branchID == branchID && $0.anchorTurnID == anchorTurnID }
            )
        )
        if let checkpoint = existing.first {
            return checkpoint.summaryText
        }

        let summaryText = makeSummary(from: transcript)
        let tokenEstimate = max(summaryText.split(whereSeparator: \.isWhitespace).count, 1)
        _ = try store.createSummaryCheckpoint(
            conversationID: conversationID,
            branchID: branchID,
            anchorTurnID: anchorTurnID,
            summaryText: summaryText,
            tokenEstimate: tokenEstimate,
            modelIdentifier: modelIdentifier
        )
        return summaryText
    }

    private func makeSummary(from transcript: [ProjectedTurn]) -> String {
        let recentTurns = transcript.suffix(6)
        let fragments = recentTurns.map { turn in
            "\(turn.role.displayName): \(turn.displayText)"
        }
        return "Checkpoint summary: " + fragments.joined(separator: " | ")
    }
}
