import Foundation
import SwiftData

struct WatchConversationStore {
    let modelContext: ModelContext
    let deviceID: String

    @discardableResult
    func createConversation(title: String? = nil, projectID: UUID? = nil) throws -> Conversation {
        let now = Date()
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let conversationTitle = trimmedTitle?.isEmpty == false ? trimmedTitle! : WatchAppLocalization.defaultConversationTitle
        let conversation = Conversation(
            projectID: projectID,
            title: conversationTitle,
            createdAt: now,
            updatedAt: now
        )
        let branch = Branch(
            conversationID: conversation.id,
            createdAt: now,
            updatedAt: now,
            type: .normal,
            isPrimary: true,
            displayName: WatchAppLocalization.defaultPrimaryBranchName
        )
        conversation.primaryBranchID = branch.id

        modelContext.insert(conversation)
        modelContext.insert(branch)

        if let projectID, let project = try? fetchProject(id: projectID) {
            project.updatedAt = now
        }

        try modelContext.save()
        return conversation
    }

    @discardableResult
    func appendTurn(
        conversationID: UUID,
        branchID: UUID,
        role: WatchTurnRole,
        text: String,
        status: WatchTurnStatus = .complete
    ) throws -> Turn {
        let normalizedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedText.isEmpty == false else {
            throw WatchConversationDataError.emptyTurnText
        }

        let branch = try fetchBranch(id: branchID, conversationID: conversationID)
        let conversation = try fetchConversation(id: conversationID)
        let now = Date()
        let turn = Turn(
            conversationID: conversationID,
            branchID: branchID,
            parentTurnID: branch.headTurnID,
            role: role,
            createdAt: now,
            updatedAt: now,
            deviceID: deviceID,
            status: status,
            contentPreview: String(normalizedText.prefix(120))
        )
        let textPart = MessagePart(
            turnID: turn.id,
            ordinal: 0,
            partType: .text,
            text: normalizedText
        )

        modelContext.insert(turn)
        modelContext.insert(textPart)

        if branch.rootTurnID == nil {
            branch.rootTurnID = turn.id
        }
        branch.headTurnID = turn.id
        branch.updatedAt = now
        conversation.updatedAt = now
        applyAutomaticTitleIfNeeded(conversation: conversation, firstMessage: normalizedText)
        try modelContext.save()
#if canImport(WatchConnectivity)
        WatchCompanionSyncService.shared.syncConversationIfPossible(conversationID: conversationID, modelContext: modelContext)
#endif
        return turn
    }

    @discardableResult
    func createAssistantPlaceholder(conversationID: UUID, branchID: UUID) throws -> Turn {
        let branch = try fetchBranch(id: branchID, conversationID: conversationID)
        let conversation = try fetchConversation(id: conversationID)
        let now = Date()
        let turn = Turn(
            conversationID: conversationID,
            branchID: branchID,
            parentTurnID: branch.headTurnID,
            role: .assistant,
            createdAt: now,
            updatedAt: now,
            deviceID: deviceID,
            status: .pending,
            contentPreview: WatchAppLocalization.thinkingPlaceholderToken
        )
        let textPart = MessagePart(
            turnID: turn.id,
            ordinal: 0,
            partType: .text,
            text: WatchAppLocalization.thinkingPlaceholderToken
        )
        modelContext.insert(turn)
        modelContext.insert(textPart)

        if branch.rootTurnID == nil {
            branch.rootTurnID = turn.id
        }
        branch.headTurnID = turn.id
        branch.updatedAt = now
        conversation.updatedAt = now
        try modelContext.save()
#if canImport(WatchConnectivity)
        WatchCompanionSyncService.shared.syncConversationIfPossible(conversationID: conversationID, modelContext: modelContext)
#endif
        return turn
    }

    func updateTurn(
        turnID: UUID,
        text: String,
        status: WatchTurnStatus
    ) throws {
        let turn = try fetchTurn(id: turnID)
        let now = Date()
        turn.status = status
        turn.updatedAt = now
        turn.contentPreview = String(text.prefix(120))

        let part = try fetchOrCreateTextPart(turnID: turnID)
        part.text = text

        if let branch = try? fetchBranch(id: turn.branchID, conversationID: turn.conversationID) {
            branch.updatedAt = now
        }
        if let conversation = try? fetchConversation(id: turn.conversationID) {
            conversation.updatedAt = now
        }
        try modelContext.save()
#if canImport(WatchConnectivity)
        WatchCompanionSyncService.shared.syncConversationIfPossible(conversationID: turn.conversationID, modelContext: modelContext)
#endif
    }

    private func applyAutomaticTitleIfNeeded(conversation: Conversation, firstMessage: String) {
        let trimmedTitle = conversation.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedTitle == WatchAppLocalization.defaultConversationTitle else {
            return
        }

        let candidate = firstMessage
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard candidate.isEmpty == false else {
            return
        }

        conversation.title = String(candidate.prefix(28))
    }

    private func fetchConversation(id: UUID) throws -> Conversation {
        let descriptor = FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == id })
        guard let conversation = try modelContext.fetch(descriptor).first else {
            throw WatchConversationDataError.conversationNotFound(id)
        }
        return conversation
    }

    private func fetchProject(id: UUID) throws -> Project {
        let descriptor = FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })
        guard let project = try modelContext.fetch(descriptor).first else {
            throw WatchConversationDataError.conversationNotFound(id)
        }
        return project
    }

    private func fetchBranch(id: UUID, conversationID: UUID) throws -> Branch {
        let descriptor = FetchDescriptor<Branch>(
            predicate: #Predicate { $0.id == id && $0.conversationID == conversationID }
        )
        guard let branch = try modelContext.fetch(descriptor).first else {
            throw WatchConversationDataError.branchNotFound(id)
        }
        return branch
    }

    private func fetchTurn(id: UUID) throws -> Turn {
        let descriptor = FetchDescriptor<Turn>(predicate: #Predicate { $0.id == id })
        guard let turn = try modelContext.fetch(descriptor).first else {
            throw WatchConversationDataError.turnNotFound(id)
        }
        return turn
    }

    private func fetchOrCreateTextPart(turnID: UUID) throws -> MessagePart {
        let descriptor = FetchDescriptor<MessagePart>(predicate: #Predicate { $0.turnID == turnID })
        if let part = try modelContext.fetch(descriptor).sorted(by: { $0.ordinal < $1.ordinal }).first {
            return part
        }

        let part = MessagePart(turnID: turnID, ordinal: 0, partType: .text, text: nil)
        modelContext.insert(part)
        return part
    }
}

struct WatchConversationProjectionService {
    let modelContext: ModelContext

    func projectTranscript(conversationID: UUID, branchID: UUID, headTurnID: UUID? = nil) throws -> [WatchProjectedTurn] {
        let branchDescriptor = FetchDescriptor<Branch>(
            predicate: #Predicate { $0.id == branchID && $0.conversationID == conversationID }
        )
        guard let branch = try modelContext.fetch(branchDescriptor).first else {
            throw WatchConversationDataError.branchNotFound(branchID)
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
                    WatchProjectedMessagePart(
                        id: $0.id,
                        ordinal: $0.ordinal,
                        partType: $0.partType,
                        text: $0.text
                    )
                }
            return WatchProjectedTurn(
                id: turn.id,
                role: turn.role,
                status: turn.status,
                createdAt: turn.createdAt,
                contentPreview: turn.contentPreview,
                parts: parts
            )
        }
    }
}
