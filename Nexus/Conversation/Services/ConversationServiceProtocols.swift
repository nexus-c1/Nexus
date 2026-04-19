import Foundation

struct ProjectedMessagePart: Identifiable, Sendable {
    let id: UUID
    let ordinal: Int
    let partType: MessagePartType
    let text: String?
    let blobRef: String?
    let metadataJSON: Data?

    nonisolated var attachment: ConversationAttachment? {
        if let metadataJSON,
           let attachment = try? JSONDecoder().decode(ConversationAttachment.self, from: metadataJSON) {
            return attachment
        }

        guard partType == .attachment,
              let blobRef,
              let text else {
            return nil
        }

        let displayName = text
            .replacingOccurrences(of: "- ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard displayName.isEmpty == false else {
            return nil
        }

        return ConversationAttachment(
            displayName: displayName,
            resolvedPath: blobRef
        )
    }
}

struct ProjectedTurn: Identifiable, Sendable {
    let id: UUID
    let role: TurnRole
    let status: TurnStatus
    let createdAt: Date
    let contentPreview: String
    let parts: [ProjectedMessagePart]

    nonisolated var displayText: String {
        let combined = parts
            .sorted { $0.ordinal < $1.ordinal }
            .compactMap(\.text)
            .joined()
        let resolved = combined.isEmpty ? contentPreview : combined

        if AppLocalization.isThinkingPlaceholderText(resolved) {
            return ""
        }

        if AppLocalization.isThinkingStoppedText(resolved) {
            return AppLocalization.thinkingStoppedLabel
        }

        if status == .failed && resolved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return AppLocalization.generationFailedLabel
        }

        return resolved
    }

    nonisolated var displayTextExcludingAttachments: String {
        let combined = parts
            .sorted { $0.ordinal < $1.ordinal }
            .filter { $0.partType != .attachment }
            .compactMap(\.text)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if combined.isEmpty {
            return attachments.isEmpty ? displayText : ""
        }
        return combined
    }

    nonisolated var attachments: [ConversationAttachment] {
        parts
            .sorted { $0.ordinal < $1.ordinal }
            .compactMap(\.attachment)
    }
}

protocol ConversationStore {
    @discardableResult
    func createProject(title: String) throws -> Project

    @discardableResult
    func createConversation(
        title: String?,
        projectID: UUID?,
        toolAccessMode: ConversationToolAccessMode?,
        toolCallLimit: Int?
    ) throws -> Conversation

    @discardableResult
    func appendTurn(
        conversationID: UUID,
        branchID: UUID,
        role: TurnRole,
        text: String,
        attachments: [ConversationAttachment],
        status: TurnStatus
    ) throws -> Turn

    @discardableResult
    func createAssistantTurn(
        conversationID: UUID,
        branchID: UUID,
        placeholderText: String
    ) throws -> Turn

    func updateTurnStatus(turnID: UUID, status: TurnStatus) throws

    func replaceTurnContent(
        turnID: UUID,
        text: String,
        status: TurnStatus,
        attachments: [ConversationAttachment]?
    ) throws

    func appendAttachments(
        turnID: UUID,
        attachments: [ConversationAttachment]
    ) throws

    @discardableResult
    func startGenerationRun(
        turnID: UUID,
        modelProvider: String,
        modelIdentifier: String,
        promptVersion: String,
        inferenceProfile: String,
        seed: UInt64?
    ) throws -> GenerationRun

    func completeGenerationRun(
        runID: UUID,
        finishReason: FinishReason,
        tokenCountInput: Int?,
        tokenCountOutput: Int?
    ) throws

    func updateGenerationRunThinkingText(
        runID: UUID,
        thinkingText: String?
    ) throws

    @discardableResult
    func startToolCall(
        generationRunID: UUID,
        toolName: String,
        inputJSON: Data
    ) throws -> ToolCall

    func completeToolCall(
        toolCallID: UUID,
        status: ToolCallStatus,
        outputJSON: Data?,
        errorCode: String?,
        errorText: String?,
        resultSummary: String?
    ) throws

    @discardableResult
    func createSummaryCheckpoint(
        conversationID: UUID,
        branchID: UUID,
        anchorTurnID: UUID,
        summaryText: String,
        tokenEstimate: Int,
        modelIdentifier: String
    ) throws -> SummaryCheckpoint
}

extension ConversationStore {
    func replaceTurnContent(
        turnID: UUID,
        text: String,
        status: TurnStatus
    ) throws {
        try replaceTurnContent(
            turnID: turnID,
            text: text,
            status: status,
            attachments: nil
        )
    }
}

protocol BranchResolver {
    @discardableResult
    func createBranch(
        conversationID: UUID,
        from branchID: UUID,
        headTurnID: UUID?,
        name: String?,
        type: BranchType,
        makePrimary: Bool
    ) throws -> Branch

    func setPrimaryBranch(conversationID: UUID, branchID: UUID) throws
}

protocol ConversationProjectionService {
    func projectTranscript(
        conversationID: UUID,
        branchID: UUID,
        headTurnID: UUID?
    ) throws -> [ProjectedTurn]
}
