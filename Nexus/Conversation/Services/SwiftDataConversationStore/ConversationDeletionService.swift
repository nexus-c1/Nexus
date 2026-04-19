import Foundation
import SwiftData

enum ConversationDeletionError: LocalizedError {
    case branchHasNoReplacement
    case cannotDeleteLastBranch
    case nodeNotInBranch

    var errorDescription: String? {
        switch self {
        case .branchHasNoReplacement:
            return "No replacement branch is available."
        case .cannotDeleteLastBranch:
            return "The last branch in a conversation cannot be deleted."
        case .nodeNotInBranch:
            return "The selected node is not part of that branch."
        }
    }
}

struct ConversationDeletionService {
    let modelContext: ModelContext

    func deleteConversation(conversationID: UUID) throws {
        let branches = try fetchBranches(conversationID: conversationID)
        let turns = try fetchTurns(conversationID: conversationID)
        let turnIDs = Set(turns.map(\.id))
        let runIDs = try fetchGenerationRuns(turnIDs: turnIDs).map(\.id)
        let toolCallIDs = try fetchToolCalls(runIDs: Set(runIDs)).map(\.id)

        try deleteArtifacts(
            conversationID: conversationID,
            branchIDs: Set(branches.map(\.id)),
            turnIDs: turnIDs,
            generationRunIDs: Set(runIDs),
            toolCallIDs: Set(toolCallIDs)
        )

        for turn in turns {
            modelContext.delete(turn)
        }
        for branch in branches {
            modelContext.delete(branch)
        }
        if let conversation = try fetchConversation(conversationID) {
            modelContext.delete(conversation)
        }
        try modelContext.save()
    }

    @discardableResult
    func deleteBranch(conversationID: UUID, branchID: UUID) throws -> UUID {
        var branches = try fetchBranches(conversationID: conversationID)
        guard branches.count > 1 else {
            throw ConversationDeletionError.cannotDeleteLastBranch
        }
        guard let branch = branches.first(where: { $0.id == branchID }) else {
            throw ConversationDataError.branchNotFound(branchID)
        }
        guard let conversation = try fetchConversation(conversationID) else {
            throw ConversationDataError.conversationNotFound(conversationID)
        }

        let ownedTurns = try fetchTurns(conversationID: conversationID).filter { $0.branchID == branchID }
        let turnIDs = Set(ownedTurns.map(\.id))
        let runIDs = try fetchGenerationRuns(turnIDs: turnIDs).map(\.id)
        let toolCallIDs = try fetchToolCalls(runIDs: Set(runIDs)).map(\.id)

        try deleteArtifacts(
            conversationID: conversationID,
            branchIDs: [branchID],
            turnIDs: turnIDs,
            generationRunIDs: Set(runIDs),
            toolCallIDs: Set(toolCallIDs)
        )

        for turn in ownedTurns {
            modelContext.delete(turn)
        }

        for candidate in branches where candidate.parentBranchID == branchID {
            candidate.parentBranchID = branch.parentBranchID
        }

        modelContext.delete(branch)

        branches.removeAll { $0.id == branchID }
        let replacementBranch = branches.sorted { lhs, rhs in
            if lhs.isPrimary != rhs.isPrimary {
                return lhs.isPrimary && !rhs.isPrimary
            }
            return lhs.updatedAt > rhs.updatedAt
        }.first

        guard let replacementBranch else {
            throw ConversationDeletionError.branchHasNoReplacement
        }

        let now = Date()
        for candidate in branches {
            candidate.isPrimary = candidate.id == replacementBranch.id
        }
        conversation.primaryBranchID = replacementBranch.id
        conversation.updatedAt = now
        replacementBranch.updatedAt = now
        try modelContext.save()
        return replacementBranch.id
    }

    @discardableResult
    func deleteNode(
        conversationID: UUID,
        branchID: UUID,
        turnID: UUID
    ) throws -> UUID? {
        guard let branch = try fetchBranch(branchID, conversationID: conversationID) else {
            throw ConversationDataError.branchNotFound(branchID)
        }
        guard let conversation = try fetchConversation(conversationID) else {
            throw ConversationDataError.conversationNotFound(conversationID)
        }

        let turns = try fetchTurns(conversationID: conversationID)
        let turnsByID = Dictionary(
            turns.map { ($0.id, $0) },
            uniquingKeysWith: { current, candidate in
                candidate.updatedAt >= current.updatedAt ? candidate : current
            }
        )

        var lineage: [Turn] = []
        var nextTurnID = branch.headTurnID
        while let currentTurnID = nextTurnID, let turn = turnsByID[currentTurnID] {
            lineage.append(turn)
            if currentTurnID == turnID {
                break
            }
            nextTurnID = turn.parentTurnID
        }

        guard lineage.contains(where: { $0.id == turnID }) else {
            throw ConversationDeletionError.nodeNotInBranch
        }

        guard let selectedTurn = turnsByID[turnID] else {
            throw ConversationDataError.turnNotFound(turnID)
        }

        let branchOwnedTurnIDsToDelete: Set<UUID>
        let newHeadTurnID: UUID?

        if selectedTurn.branchID == branchID {
            branchOwnedTurnIDsToDelete = Set(
                lineage
                    .prefix { $0.id != turnID }
                    .map(\.id)
            ).union([turnID])
            newHeadTurnID = selectedTurn.parentTurnID
        } else {
            branchOwnedTurnIDsToDelete = Set(lineage.map(\.id)).subtracting([turnID])
                .filter { turnsByID[$0]?.branchID == branchID }
            newHeadTurnID = turnID
        }

        let ownedTurnsToDelete = turns.filter { branchOwnedTurnIDsToDelete.contains($0.id) && $0.branchID == branchID }
        let runIDs = try fetchGenerationRuns(turnIDs: branchOwnedTurnIDsToDelete).map(\.id)
        let toolCallIDs = try fetchToolCalls(runIDs: Set(runIDs)).map(\.id)

        try deleteArtifacts(
            conversationID: conversationID,
            branchIDs: [branchID],
            turnIDs: branchOwnedTurnIDsToDelete,
            generationRunIDs: Set(runIDs),
            toolCallIDs: Set(toolCallIDs)
        )

        for turn in ownedTurnsToDelete {
            modelContext.delete(turn)
        }

        let now = Date()
        branch.headTurnID = newHeadTurnID
        branch.updatedAt = now
        conversation.updatedAt = now
        try modelContext.save()
        return newHeadTurnID
    }

    private func deleteArtifacts(
        conversationID: UUID,
        branchIDs: Set<UUID>,
        turnIDs: Set<UUID>,
        generationRunIDs: Set<UUID>,
        toolCallIDs: Set<UUID>
    ) throws {
        if turnIDs.isEmpty == false {
            for part in try fetchMessageParts(turnIDs: turnIDs) {
                modelContext.delete(part)
            }
        }

        if toolCallIDs.isEmpty == false {
            for result in try fetchToolResults(toolCallIDs: toolCallIDs) {
                modelContext.delete(result)
            }
            for toolCall in try fetchToolCalls(ids: toolCallIDs) {
                modelContext.delete(toolCall)
            }
        }

        if generationRunIDs.isEmpty == false {
            for run in try fetchGenerationRuns(ids: generationRunIDs) {
                modelContext.delete(run)
            }
        }

        for checkpoint in try fetchSummaryCheckpoints(conversationID: conversationID, branchIDs: branchIDs, turnIDs: turnIDs) {
            modelContext.delete(checkpoint)
        }
        for snapshot in try fetchActivitySnapshots(conversationID: conversationID, branchIDs: branchIDs) {
            modelContext.delete(snapshot)
        }
        for mergeRecord in try fetchMergeRecords(conversationID: conversationID, branchIDs: branchIDs, turnIDs: turnIDs) {
            modelContext.delete(mergeRecord)
        }
    }

    private func fetchConversation(_ id: UUID) throws -> Conversation? {
        try modelContext.fetch(FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == id })).first
    }

    private func fetchBranch(_ id: UUID, conversationID: UUID) throws -> Branch? {
        try modelContext.fetch(
            FetchDescriptor<Branch>(predicate: #Predicate { $0.id == id && $0.conversationID == conversationID })
        ).first
    }

    private func fetchBranches(conversationID: UUID) throws -> [Branch] {
        try modelContext.fetch(FetchDescriptor<Branch>(predicate: #Predicate { $0.conversationID == conversationID }))
    }

    private func fetchTurns(conversationID: UUID) throws -> [Turn] {
        try modelContext.fetch(FetchDescriptor<Turn>(predicate: #Predicate { $0.conversationID == conversationID }))
    }

    private func fetchMessageParts(turnIDs: Set<UUID>) throws -> [MessagePart] {
        try modelContext.fetch(FetchDescriptor<MessagePart>()).filter { turnIDs.contains($0.turnID) }
    }

    private func fetchGenerationRuns(turnIDs: Set<UUID>) throws -> [GenerationRun] {
        try modelContext.fetch(FetchDescriptor<GenerationRun>()).filter { turnIDs.contains($0.turnID) }
    }

    private func fetchGenerationRuns(ids: Set<UUID>) throws -> [GenerationRun] {
        try modelContext.fetch(FetchDescriptor<GenerationRun>()).filter { ids.contains($0.id) }
    }

    private func fetchToolCalls(runIDs: Set<UUID>) throws -> [ToolCall] {
        try modelContext.fetch(FetchDescriptor<ToolCall>()).filter { runIDs.contains($0.generationRunID) }
    }

    private func fetchToolCalls(ids: Set<UUID>) throws -> [ToolCall] {
        try modelContext.fetch(FetchDescriptor<ToolCall>()).filter { ids.contains($0.id) }
    }

    private func fetchToolResults(toolCallIDs: Set<UUID>) throws -> [ToolResult] {
        try modelContext.fetch(FetchDescriptor<ToolResult>()).filter { toolCallIDs.contains($0.toolCallID) }
    }

    private func fetchSummaryCheckpoints(
        conversationID: UUID,
        branchIDs: Set<UUID>,
        turnIDs: Set<UUID>
    ) throws -> [SummaryCheckpoint] {
        try modelContext.fetch(
            FetchDescriptor<SummaryCheckpoint>(predicate: #Predicate { $0.conversationID == conversationID })
        ).filter { checkpoint in
            (branchIDs.isEmpty == false && branchIDs.contains(checkpoint.branchID)) ||
            (turnIDs.isEmpty == false && turnIDs.contains(checkpoint.anchorTurnID))
        }
    }

    private func fetchActivitySnapshots(conversationID: UUID, branchIDs: Set<UUID>) throws -> [ActivitySnapshot] {
        try modelContext.fetch(
            FetchDescriptor<ActivitySnapshot>(predicate: #Predicate { $0.conversationID == conversationID })
        ).filter { snapshot in
            branchIDs.isEmpty || branchIDs.contains(snapshot.branchID)
        }
    }

    private func fetchMergeRecords(
        conversationID: UUID,
        branchIDs: Set<UUID>,
        turnIDs: Set<UUID>
    ) throws -> [MergeRecord] {
        try modelContext.fetch(
            FetchDescriptor<MergeRecord>(predicate: #Predicate { $0.conversationID == conversationID })
        ).filter { record in
            branchIDs.contains(record.sourceBranchAID) ||
            branchIDs.contains(record.sourceBranchBID) ||
            (record.mergedBranchID.map { branchIDs.contains($0) } ?? false) ||
            (record.mergedTurnID.map { turnIDs.contains($0) } ?? false) ||
            (record.sourceHeadTurnAID.map { turnIDs.contains($0) } ?? false) ||
            (record.sourceHeadTurnBID.map { turnIDs.contains($0) } ?? false)
        }
    }
}
