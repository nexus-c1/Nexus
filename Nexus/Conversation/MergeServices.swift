import Foundation
import SwiftData

struct BranchComparison: Sendable {
    let sourceA: Branch
    let sourceB: Branch
    let transcriptA: [ProjectedTurn]
    let transcriptB: [ProjectedTurn]
    let summary: String
}

protocol MergeService {
    func compare(
        conversationID: UUID,
        branchAID: UUID,
        branchBID: UUID,
        headTurnAID: UUID?,
        headTurnBID: UUID?
    ) throws -> BranchComparison

    @MainActor
    @discardableResult
    func merge(
        conversationID: UUID,
        branchAID: UUID,
        branchBID: UUID,
        headTurnAID: UUID?,
        headTurnBID: UUID?,
        explanation: String?
    ) async throws -> MergeRecord
}

enum MergeServiceError: LocalizedError {
    case identicalBranches(UUID)

    var errorDescription: String? {
        switch self {
        case .identicalBranches(let branchID):
            return AppLocalization.format(
                "Cannot merge the same branch twice: %@",
                default: "Cannot merge the same branch twice: %@",
                branchID.uuidString
            )
        }
    }
}

struct LocalMergeService: MergeService {
    let modelContext: ModelContext
    let projectionService: ConversationProjectionService
    let branchResolver: BranchResolver
    let conversationStore: ConversationStore
    let modelService: AIModelCallingService

    func compare(
        conversationID: UUID,
        branchAID: UUID,
        branchBID: UUID,
        headTurnAID: UUID? = nil,
        headTurnBID: UUID? = nil
    ) throws -> BranchComparison {
        guard branchAID != branchBID else {
            throw MergeServiceError.identicalBranches(branchAID)
        }
        let branchA = try fetchBranch(conversationID: conversationID, branchID: branchAID)
        let branchB = try fetchBranch(conversationID: conversationID, branchID: branchBID)
        let transcriptA = try projectionService.projectTranscript(
            conversationID: conversationID,
            branchID: branchAID,
            headTurnID: headTurnAID
        )
        let transcriptB = try projectionService.projectTranscript(
            conversationID: conversationID,
            branchID: branchBID,
            headTurnID: headTurnBID
        )

        return BranchComparison(
            sourceA: branchA,
            sourceB: branchB,
            transcriptA: transcriptA,
            transcriptB: transcriptB,
            summary: AppLocalization.format(
                "Comparing %@ with %@",
                default: "Comparing %@ with %@",
                branchA.displayName,
                branchB.displayName
            )
        )
    }

    @MainActor
    @discardableResult
    func merge(
        conversationID: UUID,
        branchAID: UUID,
        branchBID: UUID,
        headTurnAID: UUID? = nil,
        headTurnBID: UUID? = nil,
        explanation: String? = nil
    ) async throws -> MergeRecord {
        let comparison = try compare(
            conversationID: conversationID,
            branchAID: branchAID,
            branchBID: branchBID,
            headTurnAID: headTurnAID,
            headTurnBID: headTurnBID
        )
        let mergedText = try await generateMergedContinuation(for: comparison, explicitExplanation: explanation)
        let sharedAncestorTurnID = sharedAncestorTurnID(for: comparison)
        let mergedBranch = try branchResolver.createBranch(
            conversationID: conversationID,
            from: branchAID,
            headTurnID: sharedAncestorTurnID,
            name: AppLocalization.format(
                "Merge %@ + %@",
                default: "Merge %@ + %@",
                comparison.sourceA.displayName,
                comparison.sourceB.displayName
            ),
            type: .mergeResult,
            makePrimary: true
        )
        _ = try conversationStore.appendTurn(
            conversationID: conversationID,
            branchID: mergedBranch.id,
            role: .system,
            text: mergedContextTranscript(for: comparison, sharedAncestorTurnID: sharedAncestorTurnID),
            attachments: [],
            status: .complete
        )
        let mergedTurn = try conversationStore.appendTurn(
            conversationID: conversationID,
            branchID: mergedBranch.id,
            role: .assistant,
            text: mergedText,
            attachments: [],
            status: .complete
        )
        let record = MergeRecord(
            conversationID: conversationID,
            sourceBranchAID: branchAID,
            sourceBranchBID: branchBID,
            sourceHeadTurnAID: headTurnAID ?? comparison.sourceA.headTurnID,
            sourceHeadTurnBID: headTurnBID ?? comparison.sourceB.headTurnID,
            createdAt: .now,
            strategy: .syntheticContinuation,
            status: .completed,
            mergedBranchID: mergedBranch.id,
            mergedTurnID: mergedTurn.id,
            explanation: explanation ?? mergeExplanationSummary(for: comparison)
        )

        modelContext.insert(record)
        try modelContext.save()

        return record
    }

    private func generateMergedContinuation(
        for comparison: BranchComparison,
        explicitExplanation: String?
    ) async throws -> String {
        let descriptor = try mergeProviderDescriptor()
        let settings = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        let request = ModelGenerationRequest(
            normalizedInput: mergePromptInput(for: comparison, explicitExplanation: explicitExplanation),
            systemPrompt: mergeSystemPrompt,
            transcript: [],
            temperature: max(settings.mergeTemperature ?? 0.3, 0)
        )
        let result = try await modelService.generate(using: descriptor, request: request)
        return result.text
    }

    private func mergeProviderDescriptor() throws -> ModelProviderDescriptor {
        let activeDescriptor = try modelService.activeProviderDescriptor()
        let settings = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        let overrideModelIdentifier = settings.mergeModelIdentifier?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard overrideModelIdentifier.isEmpty == false else {
            return activeDescriptor
        }

        return ModelProviderDescriptor(
            source: activeDescriptor.source,
            providerLabel: activeDescriptor.providerLabel,
            modelIdentifier: overrideModelIdentifier,
            baseURL: activeDescriptor.baseURL,
            apiKey: activeDescriptor.apiKey,
            visionEnabled: activeDescriptor.visionEnabled
        )
    }

    private var mergeSystemPrompt: String {
        """
        You are merging two conversation branches into one assistant continuation.
        Read both branches carefully, preserve important facts from both, resolve overlap cleanly, and write one direct assistant reply that continues the conversation naturally.
        Do not describe the merge process.
        Do not mention Branch A or Branch B.
        Do not output headings.
        Return only the final merged assistant message in markdown.
        """
    }

    private func mergePromptInput(
        for comparison: BranchComparison,
        explicitExplanation: String?
    ) -> String {
        let sharedAncestorTurnID = sharedAncestorTurnID(for: comparison)
        var sections: [String] = [
            "Conversation merge request.",
            "",
            "Shared conversation context:",
            transcriptMarkdown(for: sharedTranscript(for: comparison, sharedAncestorTurnID: sharedAncestorTurnID)),
            "",
            "Branch A (\(comparison.sourceA.displayName)):",
            transcriptMarkdown(for: divergentTranscript(for: comparison.transcriptA, after: sharedAncestorTurnID)),
            "",
            "Branch B (\(comparison.sourceB.displayName)):",
            transcriptMarkdown(for: divergentTranscript(for: comparison.transcriptB, after: sharedAncestorTurnID))
        ]

        if let explicitExplanation,
           explicitExplanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            sections += [
                "",
                "Merge intent from user:",
                explicitExplanation.trimmingCharacters(in: .whitespacesAndNewlines)
            ]
        }

        sections += [
            "",
            "Write the best merged assistant continuation now."
        ]

        return sections.joined(separator: "\n")
    }

    private func transcriptMarkdown(for transcript: [ProjectedTurn]) -> String {
        guard transcript.isEmpty == false else {
            return "_No additional turns._"
        }

        return transcript
            .map { turn in
                let roleLabel = turn.role.displayName
                return "### \(roleLabel)\n\(turn.displayText)"
            }
            .joined(separator: "\n\n")
    }

    private func sharedAncestorTurnID(for comparison: BranchComparison) -> UUID? {
        let pairedTurns = zip(comparison.transcriptA, comparison.transcriptB)
        var ancestorID: UUID?

        for (turnA, turnB) in pairedTurns {
            guard turnA.id == turnB.id else {
                break
            }
            ancestorID = turnA.id
        }

        return ancestorID
    }

    private func sharedTranscript(
        for comparison: BranchComparison,
        sharedAncestorTurnID: UUID?
    ) -> [ProjectedTurn] {
        guard let sharedAncestorTurnID,
              let ancestorIndex = comparison.transcriptA.firstIndex(where: { $0.id == sharedAncestorTurnID }) else {
            return []
        }

        return Array(comparison.transcriptA[...ancestorIndex])
    }

    private func divergentTranscript(
        for transcript: [ProjectedTurn],
        after sharedAncestorTurnID: UUID?
    ) -> [ProjectedTurn] {
        guard let sharedAncestorTurnID,
              let ancestorIndex = transcript.firstIndex(where: { $0.id == sharedAncestorTurnID }) else {
            return transcript
        }

        let nextIndex = transcript.index(after: ancestorIndex)
        return nextIndex < transcript.endIndex ? Array(transcript[nextIndex...]) : []
    }

    private func mergedContextTranscript(
        for comparison: BranchComparison,
        sharedAncestorTurnID: UUID?
    ) -> String {
        let branchATurns = transcriptMarkdown(
            for: divergentTranscript(for: comparison.transcriptA, after: sharedAncestorTurnID)
        )
        let branchBTurns = transcriptMarkdown(
            for: divergentTranscript(for: comparison.transcriptB, after: sharedAncestorTurnID)
        )

        return [
            "Merged branch context.",
            "",
            "Branch A continuation (\(comparison.sourceA.displayName)):",
            branchATurns,
            "",
            "Branch B continuation (\(comparison.sourceB.displayName)):",
            branchBTurns,
            "",
            "The next assistant reply reconciles both continuations."
        ].joined(separator: "\n")
    }

    private func mergeExplanationSummary(for comparison: BranchComparison) -> String {
        "AI merge of \(comparison.sourceA.displayName) and \(comparison.sourceB.displayName)"
    }

    private func fetchBranch(conversationID: UUID, branchID: UUID) throws -> Branch {
        let descriptor = FetchDescriptor<Branch>(
            predicate: #Predicate { $0.conversationID == conversationID && $0.id == branchID }
        )
        guard let branch = try modelContext.fetch(descriptor).first else {
            throw ConversationDataError.branchNotFound(branchID)
        }
        return branch
    }
}
