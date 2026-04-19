import Foundation

struct ChatArchivePayload: Codable {
    let formatVersion: Int
    let exportedAt: Date
    let conversation: ConversationRecord
    let branches: [BranchRecord]
    let turns: [TurnRecord]
    let messageParts: [MessagePartRecord]
    let generationRuns: [GenerationRunRecord]
    let summaryCheckpoints: [SummaryCheckpointRecord]
    let mergeRecords: [MergeRecordRecord]

    init(
        formatVersion: Int = 1,
        exportedAt: Date,
        conversation: ConversationRecord,
        branches: [BranchRecord],
        turns: [TurnRecord],
        messageParts: [MessagePartRecord],
        generationRuns: [GenerationRunRecord],
        summaryCheckpoints: [SummaryCheckpointRecord],
        mergeRecords: [MergeRecordRecord]
    ) {
        self.formatVersion = formatVersion
        self.exportedAt = exportedAt
        self.conversation = conversation
        self.branches = branches
        self.turns = turns
        self.messageParts = messageParts
        self.generationRuns = generationRuns
        self.summaryCheckpoints = summaryCheckpoints
        self.mergeRecords = mergeRecords
    }

    struct ConversationRecord: Codable {
        let id: UUID
        let title: String
        let createdAt: Date
        let updatedAt: Date
        let primaryBranchID: UUID?
        let lastSummaryID: UUID?
        let archived: Bool
        let pinned: Bool
        let schemaVersion: Int

        init(from conversation: Conversation) {
            id = conversation.id
            title = conversation.title
            createdAt = conversation.createdAt
            updatedAt = conversation.updatedAt
            primaryBranchID = conversation.primaryBranchID
            lastSummaryID = conversation.lastSummaryID
            archived = conversation.archived
            pinned = conversation.pinned
            schemaVersion = conversation.schemaVersion
        }
    }

    struct BranchRecord: Codable {
        let id: UUID
        let conversationID: UUID
        let rootTurnID: UUID?
        let headTurnID: UUID?
        let parentBranchID: UUID?
        let createdAt: Date
        let updatedAt: Date
        let type: BranchType
        let isPrimary: Bool
        let displayName: String

        init(from branch: Branch) {
            id = branch.id
            conversationID = branch.conversationID
            rootTurnID = branch.rootTurnID
            headTurnID = branch.headTurnID
            parentBranchID = branch.parentBranchID
            createdAt = branch.createdAt
            updatedAt = branch.updatedAt
            type = branch.type
            isPrimary = branch.isPrimary
            displayName = branch.displayName
        }
    }

    struct TurnRecord: Codable {
        let id: UUID
        let conversationID: UUID
        let branchID: UUID
        let parentTurnID: UUID?
        let role: TurnRole
        let createdAt: Date
        let updatedAt: Date
        let deviceID: String
        let status: TurnStatus
        let contentPreview: String
        let generationRunID: UUID?
        let summaryCheckpointID: UUID?

        init(
            id: UUID,
            conversationID: UUID,
            branchID: UUID,
            parentTurnID: UUID?,
            role: TurnRole,
            createdAt: Date,
            updatedAt: Date,
            deviceID: String,
            status: TurnStatus,
            contentPreview: String,
            generationRunID: UUID?,
            summaryCheckpointID: UUID?
        ) {
            self.id = id
            self.conversationID = conversationID
            self.branchID = branchID
            self.parentTurnID = parentTurnID
            self.role = role
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.deviceID = deviceID
            self.status = status
            self.contentPreview = contentPreview
            self.generationRunID = generationRunID
            self.summaryCheckpointID = summaryCheckpointID
        }

        init(from turn: Turn) {
            id = turn.id
            conversationID = turn.conversationID
            branchID = turn.branchID
            parentTurnID = turn.parentTurnID
            role = turn.role
            createdAt = turn.createdAt
            updatedAt = turn.updatedAt
            deviceID = turn.deviceID
            status = turn.status
            contentPreview = turn.contentPreview
            generationRunID = turn.generationRunID
            summaryCheckpointID = turn.summaryCheckpointID
        }
    }

    struct MessagePartRecord: Codable {
        let id: UUID
        let turnID: UUID
        let ordinal: Int
        let partType: MessagePartType
        let text: String?
        let blobRef: String?
        let metadataJSON: Data?

        init(from part: MessagePart) {
            id = part.id
            turnID = part.turnID
            ordinal = part.ordinal
            partType = part.partType
            text = part.text
            blobRef = part.blobRef
            metadataJSON = part.metadataJSON
        }
    }

    struct GenerationRunRecord: Codable {
        let id: UUID
        let turnID: UUID
        let modelProvider: String
        let modelIdentifier: String
        let startedAt: Date
        let endedAt: Date?
        let finishReason: FinishReason?
        let promptVersion: String
        let inferenceProfile: String
        let seed: UInt64?
        let deviceID: String
        let tokenCountInput: Int?
        let tokenCountOutput: Int?
        let capturedThinkingText: String?

        init(from run: GenerationRun) {
            id = run.id
            turnID = run.turnID
            modelProvider = run.modelProvider
            modelIdentifier = run.modelIdentifier
            startedAt = run.startedAt
            endedAt = run.endedAt
            finishReason = run.finishReason
            promptVersion = run.promptVersion
            inferenceProfile = run.inferenceProfile
            seed = run.seed
            deviceID = run.deviceID
            tokenCountInput = run.tokenCountInput
            tokenCountOutput = run.tokenCountOutput
            capturedThinkingText = run.capturedThinkingText
        }
    }

    struct SummaryCheckpointRecord: Codable {
        let id: UUID
        let conversationID: UUID
        let branchID: UUID
        let anchorTurnID: UUID
        let createdAt: Date
        let summaryText: String
        let tokenEstimate: Int
        let modelIdentifier: String

        init(from checkpoint: SummaryCheckpoint) {
            id = checkpoint.id
            conversationID = checkpoint.conversationID
            branchID = checkpoint.branchID
            anchorTurnID = checkpoint.anchorTurnID
            createdAt = checkpoint.createdAt
            summaryText = checkpoint.summaryText
            tokenEstimate = checkpoint.tokenEstimate
            modelIdentifier = checkpoint.modelIdentifier
        }
    }

    struct MergeRecordRecord: Codable {
        let id: UUID
        let conversationID: UUID
        let sourceBranchAID: UUID
        let sourceBranchBID: UUID
        let sourceHeadTurnAID: UUID?
        let sourceHeadTurnBID: UUID?
        let createdAt: Date
        let strategy: MergeStrategy
        let status: MergeRecordStatus
        let mergedBranchID: UUID?
        let mergedTurnID: UUID?
        let explanation: String?

        init(from record: MergeRecord) {
            id = record.id
            conversationID = record.conversationID
            sourceBranchAID = record.sourceBranchAID
            sourceBranchBID = record.sourceBranchBID
            sourceHeadTurnAID = record.sourceHeadTurnAID
            sourceHeadTurnBID = record.sourceHeadTurnBID
            createdAt = record.createdAt
            strategy = record.strategy
            status = record.status
            mergedBranchID = record.mergedBranchID
            mergedTurnID = record.mergedTurnID
            explanation = record.explanation
        }
    }
}

enum ChatArchiveCoders {
    static let encoder: Foundation.JSONEncoder = {
        let encoder = Foundation.JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: Foundation.JSONDecoder = {
        let decoder = Foundation.JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
