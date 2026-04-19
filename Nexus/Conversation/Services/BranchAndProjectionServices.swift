import Foundation
import SwiftData

struct DefaultBranchResolver: BranchResolver {
    let modelContext: ModelContext

    @discardableResult
    func createBranch(
        conversationID: UUID,
        from branchID: UUID,
        headTurnID: UUID? = nil,
        name: String? = nil,
        type: BranchType = .manualFork,
        makePrimary: Bool = false
    ) throws -> Branch {
        try createBranch(
            conversationID: conversationID,
            from: branchID,
            headTurnID: headTurnID,
            name: name,
            type: type,
            makePrimary: makePrimary,
            allowEmptyHead: false
        )
    }

    @discardableResult
    func createBranch(
        conversationID: UUID,
        from branchID: UUID,
        headTurnID: UUID? = nil,
        name: String? = nil,
        type: BranchType = .manualFork,
        makePrimary: Bool = false,
        allowEmptyHead: Bool
    ) throws -> Branch {
        if let existingBranch = try fetchReusableBranch(
            conversationID: conversationID,
            sourceBranchID: branchID,
            headTurnID: resolveHeadTurnID(
                requestedHeadTurnID: headTurnID,
                sourceBranch: try fetchBranch(id: branchID, conversationID: conversationID),
                conversationID: conversationID,
                allowEmptyHead: allowEmptyHead
            )
        ) {
            if makePrimary {
                try setPrimaryBranch(conversationID: conversationID, branchID: existingBranch.id)
            }
            return existingBranch
        }

        return try createFreshBranch(
            conversationID: conversationID,
            from: branchID,
            headTurnID: headTurnID,
            name: name,
            type: type,
            makePrimary: makePrimary,
            allowEmptyHead: allowEmptyHead
        )
    }

    @discardableResult
    func createFreshBranch(
        conversationID: UUID,
        from branchID: UUID,
        headTurnID: UUID? = nil,
        name: String? = nil,
        type: BranchType = .manualFork,
        makePrimary: Bool = false,
        allowEmptyHead: Bool = false
    ) throws -> Branch {
        let now = Date()
        let sourceBranch = try fetchBranch(id: branchID, conversationID: conversationID)
        let conversation = try fetchConversation(id: conversationID)
        let siblingCount = try fetchBranches(conversationID: conversationID).count
        let resolvedHeadTurnID = try resolveHeadTurnID(
            requestedHeadTurnID: headTurnID,
            sourceBranch: sourceBranch,
            conversationID: conversationID,
            allowEmptyHead: allowEmptyHead
        )

        let branch = Branch(
            conversationID: conversationID,
            rootTurnID: sourceBranch.rootTurnID,
            headTurnID: resolvedHeadTurnID,
            parentBranchID: sourceBranch.id,
            createdAt: now,
            updatedAt: now,
            type: type,
            isPrimary: makePrimary,
            displayName: name ?? AppLocalization.defaultBranchName(number: siblingCount + 1)
        )

        modelContext.insert(branch)
        if makePrimary {
            try setPrimaryBranch(conversationID: conversationID, branchID: branch.id)
        } else {
            conversation.updatedAt = now
            try modelContext.save()
        }

        return branch
    }

    func setPrimaryBranch(conversationID: UUID, branchID: UUID) throws {
        let conversation = try fetchConversation(id: conversationID)
        let branches = try fetchBranches(conversationID: conversationID)
        let now = Date()

        guard branches.contains(where: { $0.id == branchID }) else {
            throw ConversationDataError.branchNotFound(branchID)
        }

        for branch in branches {
            branch.isPrimary = branch.id == branchID
            if branch.id == branchID {
                branch.updatedAt = now
            }
        }

        conversation.primaryBranchID = branchID
        conversation.updatedAt = now
        try modelContext.save()
    }

    private func fetchConversation(id: UUID) throws -> Conversation {
        let descriptor = FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == id })
        guard let conversation = try modelContext.fetch(descriptor).first else {
            throw ConversationDataError.conversationNotFound(id)
        }
        return conversation
    }

    private func fetchBranch(id: UUID, conversationID: UUID) throws -> Branch {
        let descriptor = FetchDescriptor<Branch>(
            predicate: #Predicate { $0.id == id && $0.conversationID == conversationID }
        )
        guard let branch = try modelContext.fetch(descriptor).first else {
            throw ConversationDataError.branchNotFound(id)
        }
        return branch
    }

    private func fetchBranches(conversationID: UUID) throws -> [Branch] {
        let descriptor = FetchDescriptor<Branch>(
            predicate: #Predicate { $0.conversationID == conversationID }
        )
        return try modelContext.fetch(descriptor)
    }

    private func fetchReusableBranch(
        conversationID: UUID,
        sourceBranchID: UUID,
        headTurnID: UUID?
    ) throws -> Branch? {
        guard let headTurnID else {
            return nil
        }

        return try fetchBranches(conversationID: conversationID)
            .first {
                $0.id != sourceBranchID &&
                $0.headTurnID == headTurnID &&
                $0.type != .mergeResult
            }
    }

    private func resolveHeadTurnID(
        requestedHeadTurnID: UUID?,
        sourceBranch: Branch,
        conversationID: UUID,
        allowEmptyHead: Bool
    ) throws -> UUID? {
        if requestedHeadTurnID == nil, allowEmptyHead {
            return nil
        }

        guard let requestedHeadTurnID else {
            return sourceBranch.headTurnID
        }

        let descriptor = FetchDescriptor<Turn>(
            predicate: #Predicate { $0.conversationID == conversationID }
        )
        let turns = try modelContext.fetch(descriptor)
        let turnsByID = Dictionary(
            turns.map { ($0.id, $0) },
            uniquingKeysWith: { current, candidate in
                candidate.updatedAt >= current.updatedAt ? candidate : current
            }
        )

        var nextTurnID = sourceBranch.headTurnID
        while let turnID = nextTurnID, let turn = turnsByID[turnID] {
            if turnID == requestedHeadTurnID {
                return requestedHeadTurnID
            }
            nextTurnID = turn.parentTurnID
        }

        throw ConversationDataError.invalidContinuationHead(turnID: requestedHeadTurnID, branchID: sourceBranch.id)
    }
}

struct DefaultConversationProjectionService: ConversationProjectionService {
    let modelContext: ModelContext

    func projectTranscript(conversationID: UUID, branchID: UUID) throws -> [ProjectedTurn] {
        try projectTranscript(conversationID: conversationID, branchID: branchID, headTurnID: nil)
    }

    func projectTranscript(
        conversationID: UUID,
        branchID: UUID,
        headTurnID: UUID? = nil
    ) throws -> [ProjectedTurn] {
        let branchDescriptor = FetchDescriptor<Branch>(
            predicate: #Predicate { $0.id == branchID && $0.conversationID == conversationID }
        )
        guard let branch = try modelContext.fetch(branchDescriptor).first else {
            throw ConversationDataError.branchNotFound(branchID)
        }
        guard let resolvedHeadTurnID = headTurnID ?? branch.headTurnID else {
            return []
        }

        let turns = try modelContext.fetch(
            FetchDescriptor<Turn>(predicate: #Predicate { $0.conversationID == conversationID })
        )
        let turnsByID = Dictionary(
            turns.map { ($0.id, $0) },
            uniquingKeysWith: { current, candidate in
                candidate.updatedAt >= current.updatedAt ? candidate : current
            }
        )
        let lineageTurnIDs = makeLineageTurnIDs(from: branch.headTurnID, turnsByID: turnsByID)

        guard lineageTurnIDs.contains(resolvedHeadTurnID) else {
            throw ConversationDataError.invalidContinuationHead(turnID: resolvedHeadTurnID, branchID: branchID)
        }

        var orderedTurns: [Turn] = []
        var nextTurnID: UUID? = resolvedHeadTurnID
        while let turnID = nextTurnID, let turn = turnsByID[turnID] {
            orderedTurns.append(turn)
            nextTurnID = turn.parentTurnID
        }
        orderedTurns.reverse()

        let turnIDs = Set(orderedTurns.map(\.id))
        let allParts = try modelContext.fetch(FetchDescriptor<MessagePart>())
        let partsByTurnID = Dictionary(grouping: allParts.filter { turnIDs.contains($0.turnID) }, by: \.turnID)

        return orderedTurns.map { turn in
            let parts = (partsByTurnID[turn.id] ?? [])
                .sorted { $0.ordinal < $1.ordinal }
                .map {
                    ProjectedMessagePart(
                        id: $0.id,
                        ordinal: $0.ordinal,
                        partType: $0.partType,
                        text: $0.text,
                        blobRef: $0.blobRef,
                        metadataJSON: $0.metadataJSON
                    )
                }

            return ProjectedTurn(
                id: turn.id,
                role: turn.role,
                status: turn.status,
                createdAt: turn.createdAt,
                contentPreview: turn.contentPreview,
                parts: parts
            )
        }
    }

    private func makeLineageTurnIDs(from headTurnID: UUID?, turnsByID: [UUID: Turn]) -> Set<UUID> {
        var ids: Set<UUID> = []
        var nextTurnID = headTurnID

        while let turnID = nextTurnID, let turn = turnsByID[turnID] {
            ids.insert(turnID)
            nextTurnID = turn.parentTurnID
        }

        return ids
    }
}

enum ConversationDataError: LocalizedError {
    case branchNotFound(UUID)
    case conversationNotFound(UUID)
    case emptyTurnText
    case generationRunNotFound(UUID)
    case invalidContinuationHead(turnID: UUID, branchID: UUID)
    case projectNotFound(UUID)
    case toolCallNotFound(UUID)
    case turnNotFound(UUID)

    var errorDescription: String? {
        switch self {
        case .branchNotFound(let id):
            return "Branch not found: \(id.uuidString)"
        case .conversationNotFound(let id):
            return "Conversation not found: \(id.uuidString)"
        case .emptyTurnText:
            return "Turn text cannot be empty."
        case .generationRunNotFound(let id):
            return "Generation run not found: \(id.uuidString)"
        case .invalidContinuationHead(let turnID, let branchID):
            return "Turn \(turnID.uuidString) is not in branch \(branchID.uuidString)'s history."
        case .projectNotFound(let id):
            return "Project not found: \(id.uuidString)"
        case .toolCallNotFound(let id):
            return "Tool call not found: \(id.uuidString)"
        case .turnNotFound(let id):
            return "Turn not found: \(id.uuidString)"
        }
    }
}
