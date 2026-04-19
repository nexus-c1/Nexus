import Foundation
import SwiftData

@MainActor
struct NearbyConversationImportService {
    let modelContext: ModelContext

    @discardableResult
    func upsertConversation(from snapshot: PeerLiveSnapshot) throws -> Conversation {
        let conversation = try fetchOrCreateConversation(from: snapshot)
        let branch = try fetchOrCreateBranch(from: snapshot, conversation: conversation)

        let transcript = snapshot.transcript.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        var previousTurnID: UUID?
        for liveTurn in transcript {
            let turn = try fetchOrCreateTurn(liveTurn, conversationID: conversation.id, branchID: branch.id)
            turn.parentTurnID = previousTurnID
            turn.role = liveTurn.role
            turn.createdAt = liveTurn.createdAt
            turn.updatedAt = snapshot.updatedAt
            turn.deviceID = snapshot.deviceID
            turn.status = liveTurn.status
            turn.contentPreview = preview(for: resolvedText(for: liveTurn))

            try replaceMessageParts(for: turn.id, with: liveTurn.parts)
            previousTurnID = turn.id
        }

        let headTurnID = snapshot.route.turnID ?? transcript.last?.id
        branch.rootTurnID = transcript.first?.id
        branch.headTurnID = headTurnID
        branch.updatedAt = snapshot.updatedAt
        branch.isPrimary = true

        conversation.primaryBranchID = branch.id
        conversation.updatedAt = snapshot.updatedAt

        let conversationID = conversation.id
        let branchDescriptor = FetchDescriptor<Branch>(
            predicate: #Predicate { $0.conversationID == conversationID }
        )
        let allBranches = try modelContext.fetch(branchDescriptor)
        for existingBranch in allBranches where existingBranch.id != branch.id && existingBranch.isPrimary {
            existingBranch.isPrimary = false
        }

        try modelContext.save()
        return conversation
    }

    private func fetchOrCreateConversation(from snapshot: PeerLiveSnapshot) throws -> Conversation {
        let conversationID = snapshot.route.conversationID
        let descriptor = FetchDescriptor<Conversation>(
            predicate: #Predicate { $0.id == conversationID }
        )
        if let conversation = try modelContext.fetch(descriptor).first {
            let resolvedTitle = normalizedTitle(snapshot.conversationTitle)
            if resolvedTitle.isEmpty == false {
                conversation.title = resolvedTitle
            }
            return conversation
        }

        let createdAt = snapshot.transcript.map(\.createdAt).min() ?? snapshot.updatedAt
        let conversation = Conversation(
            id: snapshot.route.conversationID,
            title: normalizedTitle(snapshot.conversationTitle),
            createdAt: createdAt,
            updatedAt: snapshot.updatedAt,
            primaryBranchID: snapshot.route.branchID
        )
        modelContext.insert(conversation)
        return conversation
    }

    private func fetchOrCreateBranch(from snapshot: PeerLiveSnapshot, conversation: Conversation) throws -> Branch {
        let branchID = snapshot.route.branchID
        let conversationID = conversation.id
        let descriptor = FetchDescriptor<Branch>(
            predicate: #Predicate { $0.id == branchID && $0.conversationID == conversationID }
        )
        if let branch = try modelContext.fetch(descriptor).first {
            if branch.displayName.isEmpty {
                branch.displayName = AppLocalization.defaultPrimaryBranchName
            }
            return branch
        }

        let createdAt = snapshot.transcript.map(\.createdAt).min() ?? snapshot.updatedAt
        let branch = Branch(
            id: branchID,
            conversationID: conversation.id,
            rootTurnID: snapshot.transcript.first?.id,
            headTurnID: snapshot.route.turnID ?? snapshot.transcript.last?.id,
            createdAt: createdAt,
            updatedAt: snapshot.updatedAt,
            type: .normal,
            isPrimary: true,
            displayName: AppLocalization.defaultPrimaryBranchName
        )
        modelContext.insert(branch)
        return branch
    }

    private func fetchOrCreateTurn(_ liveTurn: LiveProjectedTurn, conversationID: UUID, branchID: UUID) throws -> Turn {
        let descriptor = FetchDescriptor<Turn>(predicate: #Predicate { $0.id == liveTurn.id })
        if let turn = try modelContext.fetch(descriptor).first {
            return turn
        }

        let turn = Turn(
            id: liveTurn.id,
            conversationID: conversationID,
            branchID: branchID,
            role: liveTurn.role,
            createdAt: liveTurn.createdAt,
            updatedAt: liveTurn.createdAt,
            deviceID: AppDevice.currentID,
            status: liveTurn.status,
            contentPreview: preview(for: resolvedText(for: liveTurn))
        )
        modelContext.insert(turn)
        return turn
    }

    private func replaceMessageParts(for turnID: UUID, with liveParts: [LiveProjectedMessagePart]) throws {
        let descriptor = FetchDescriptor<MessagePart>(
            predicate: #Predicate { $0.turnID == turnID }
        )
        let existingParts = try modelContext.fetch(descriptor)
        let existingByID = Dictionary(
            existingParts.map { ($0.id, $0) },
            uniquingKeysWith: { _, candidate in candidate }
        )
        let liveIDs = Set(liveParts.map(\.id))

        for livePart in liveParts.sorted(by: { $0.ordinal < $1.ordinal }) {
            if let existingPart = existingByID[livePart.id] {
                existingPart.ordinal = livePart.ordinal
                existingPart.partType = livePart.partType
                existingPart.text = livePart.text
            } else {
                let part = MessagePart(
                    id: livePart.id,
                    turnID: turnID,
                    ordinal: livePart.ordinal,
                    partType: livePart.partType,
                    text: livePart.text
                )
                modelContext.insert(part)
            }
        }

        for stalePart in existingParts where liveIDs.contains(stalePart.id) == false {
            modelContext.delete(stalePart)
        }
    }

    private func resolvedText(for liveTurn: LiveProjectedTurn) -> String {
        let joined = liveTurn.parts
            .sorted { $0.ordinal < $1.ordinal }
            .compactMap(\.text)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? liveTurn.contentPreview : joined
    }

    private func normalizedTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? AppLocalization.defaultConversationTitle : trimmed
    }

    private func preview(for text: String) -> String {
        String(text.prefix(120))
    }
}
