import Foundation
import Combine
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ChatArchiveService {
    let modelContext: ModelContext

    func syncedDocuments() throws -> [SyncedChatDocument] {
        try fetchConversations().map { conversation in
            let payload = try makePayload(conversationID: conversation.id)
            let data = try ChatArchiveCoders.encoder.encode(payload)
            return SyncedChatDocument(
                conversationID: conversation.id,
                updatedAt: conversation.updatedAt,
                folderName: conversation.id.uuidString,
                payloadData: data
            )
        }
    }

    func syncedDocumentSummaries() throws -> [SyncedChatDocumentSummary] {
        try fetchConversations().map { conversation in
            SyncedChatDocumentSummary(
                conversationID: conversation.id,
                updatedAt: conversation.updatedAt,
                folderName: conversation.id.uuidString
            )
        }
    }

    func syncedDocument(conversationID: UUID) throws -> SyncedChatDocument {
        let payload = try makePayload(conversationID: conversationID)
        let data = try ChatArchiveCoders.encoder.encode(payload)
        return SyncedChatDocument(
            conversationID: conversationID,
            updatedAt: payload.conversation.updatedAt,
            folderName: conversationID.uuidString,
            payloadData: data
        )
    }

    func makeExportDocument(conversationID: UUID) throws -> (document: ChatArchiveDocument, filename: String) {
        let payload = try makePayload(conversationID: conversationID)
        let zipData = try makeArchiveData(payload: payload)

        return (
            document: ChatArchiveDocument(data: zipData),
            filename: sanitizedArchiveName(payload.conversation.title)
        )
    }

    @discardableResult
    func importChat(from url: URL) throws -> Conversation {
        let payload = try payload(from: url)
        return try importPayload(payload)
    }

    func previewImport(from url: URL) throws -> ChatArchiveImportPreview {
        let payload = try payload(from: url)
        return ChatArchiveImportPreview(
            conversationID: payload.conversation.id,
            title: payload.conversation.title,
            exportedAt: payload.exportedAt,
            updatedAt: payload.conversation.updatedAt,
            branchCount: payload.branches.count,
            turnCount: payload.turns.count
        )
    }

    @discardableResult
    func upsertSyncedChat(data: Data) throws -> Conversation {
        try upsertSyncedChatPayloadData(data)
    }

    @discardableResult
    func upsertSyncedChatPayloadData(_ payloadData: Data) throws -> Conversation {
        let payload = try ChatArchiveCoders.decoder.decode(ChatArchivePayload.self, from: payloadData)
        guard payload.formatVersion == 1 else {
            throw ChatTransferError.unsupportedArchiveVersion(payload.formatVersion)
        }

        return try upsertPayload(payload)
    }

    @discardableResult
    func upsertSyncedChatArchiveData(_ data: Data) throws -> Conversation {
        let entries = try SimpleZipArchive.readArchive(data: data)
        guard let payloadData = entries.first(where: { $0.path == "conversation.json" })?.data else {
            throw ChatTransferError.missingConversationPayload
        }
        return try upsertSyncedChatPayloadData(payloadData)
    }

    func makePayload(conversationID: UUID) throws -> ChatArchivePayload {
        guard let conversation = try modelContext.fetch(
            FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == conversationID })
        ).first else {
            throw ChatTransferError.conversationNotFound(conversationID)
        }

        let branches = try modelContext.fetch(
            FetchDescriptor<Branch>(predicate: #Predicate { $0.conversationID == conversationID })
        ).sorted { $0.createdAt < $1.createdAt }

        let turns = try modelContext.fetch(
            FetchDescriptor<Turn>(predicate: #Predicate { $0.conversationID == conversationID })
        ).sorted { $0.createdAt < $1.createdAt }
        let turnIDs = Set(turns.map(\.id))

        // MessagePart and GenerationRun lack a conversationID column, so we
        // fetch per-turn to avoid scanning the entire store.
        var messageParts: [MessagePart] = []
        var generationRuns: [GenerationRun] = []
        for turnID in turnIDs {
            let parts = try modelContext.fetch(
                FetchDescriptor<MessagePart>(predicate: #Predicate { $0.turnID == turnID })
            )
            messageParts.append(contentsOf: parts)

            let runs = try modelContext.fetch(
                FetchDescriptor<GenerationRun>(predicate: #Predicate { $0.turnID == turnID })
            )
            generationRuns.append(contentsOf: runs)
        }
        messageParts.sort {
            if $0.turnID != $1.turnID {
                return $0.turnID.uuidString < $1.turnID.uuidString
            }
            return $0.ordinal < $1.ordinal
        }
        generationRuns.sort { $0.startedAt < $1.startedAt }

        let summaryCheckpoints = try modelContext.fetch(
            FetchDescriptor<SummaryCheckpoint>(predicate: #Predicate { $0.conversationID == conversationID })
        ).sorted { $0.createdAt < $1.createdAt }

        let mergeRecords = try modelContext.fetch(
            FetchDescriptor<MergeRecord>(predicate: #Predicate { $0.conversationID == conversationID })
        ).sorted { $0.createdAt < $1.createdAt }

        return ChatArchivePayload(
            exportedAt: .now,
            conversation: .init(from: conversation),
            branches: branches.map(ChatArchivePayload.BranchRecord.init(from:)),
            turns: turns.map(ChatArchivePayload.TurnRecord.init(from:)),
            messageParts: messageParts.map(ChatArchivePayload.MessagePartRecord.init(from:)),
            generationRuns: generationRuns.map(ChatArchivePayload.GenerationRunRecord.init(from:)),
            summaryCheckpoints: summaryCheckpoints.map(ChatArchivePayload.SummaryCheckpointRecord.init(from:)),
            mergeRecords: mergeRecords.map(ChatArchivePayload.MergeRecordRecord.init(from:))
        )
    }

    private func makeArchiveData(payload: ChatArchivePayload) throws -> Data {
        let data = try ChatArchiveCoders.encoder.encode(payload)
        return try SimpleZipArchive.makeArchive(entries: [
            .init(path: "conversation.json", data: data)
        ])
    }

    private func payload(from url: URL) throws -> ChatArchivePayload {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let payload: ChatArchivePayload
        if url.hasDirectoryPath {
            let payloadURL = url.appending(path: "conversation.json")
            guard FileManager.default.fileExists(atPath: payloadURL.path) else {
                throw ChatTransferError.missingConversationPayload
            }
            payload = try ChatArchiveCoders.decoder.decode(ChatArchivePayload.self, from: Data(contentsOf: payloadURL))
        } else {
            let archiveSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            if archiveSize > 128 * 1024 * 1024 {
                throw ChatTransferError.archiveTooLarge(archiveSize)
            }
            let archiveData = try Data(contentsOf: url)
            let entries = try SimpleZipArchive.readArchive(data: archiveData)
            guard let payloadData = entries.first(where: { $0.path == "conversation.json" })?.data else {
                throw ChatTransferError.missingConversationPayload
            }
            payload = try ChatArchiveCoders.decoder.decode(ChatArchivePayload.self, from: payloadData)
        }

        guard payload.formatVersion == 1 else {
            throw ChatTransferError.unsupportedArchiveVersion(payload.formatVersion)
        }
        return payload
    }

    private func fetchConversations() throws -> [Conversation] {
        try modelContext.fetch(FetchDescriptor<Conversation>())
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func importPayload(_ payload: ChatArchivePayload, projectID: UUID? = nil) throws -> Conversation {
        do {
            let payload = normalizedPayload(payload)
            let now = Date()
            let newConversationID = UUID()
            let branchIDMap = Dictionary(payload.branches.map { ($0.id, UUID()) }, uniquingKeysWith: { current, _ in current })
            let turnIDMap = Dictionary(payload.turns.map { ($0.id, UUID()) }, uniquingKeysWith: { current, _ in current })
            let messagePartIDMap = Dictionary(payload.messageParts.map { ($0.id, UUID()) }, uniquingKeysWith: { current, _ in current })
            let generationRunIDMap = Dictionary(payload.generationRuns.map { ($0.id, UUID()) }, uniquingKeysWith: { current, _ in current })
            let checkpointIDMap = Dictionary(payload.summaryCheckpoints.map { ($0.id, UUID()) }, uniquingKeysWith: { current, _ in current })
            let importedConversation = Conversation(
                id: newConversationID,
                projectID: projectID,
                title: importedTitle(for: payload.conversation.title),
                createdAt: payload.conversation.createdAt,
                updatedAt: now,
                primaryBranchID: try optionalMappedID(branchIDMap, sourceID: payload.conversation.primaryBranchID, field: "conversation.primaryBranchID"),
                lastSummaryID: try optionalMappedID(checkpointIDMap, sourceID: payload.conversation.lastSummaryID, field: "conversation.lastSummaryID"),
                archived: payload.conversation.archived,
                pinned: payload.conversation.pinned,
                schemaVersion: payload.conversation.schemaVersion
            )
            modelContext.insert(importedConversation)

            for branchRecord in payload.branches {
                let branch = Branch(
                    id: try mappedID(branchIDMap, sourceID: branchRecord.id, field: "branches.id"),
                    conversationID: newConversationID,
                    rootTurnID: try optionalMappedID(turnIDMap, sourceID: branchRecord.rootTurnID, field: "branches.rootTurnID"),
                    headTurnID: try optionalMappedID(turnIDMap, sourceID: branchRecord.headTurnID, field: "branches.headTurnID"),
                    parentBranchID: try optionalMappedID(branchIDMap, sourceID: branchRecord.parentBranchID, field: "branches.parentBranchID"),
                    createdAt: branchRecord.createdAt,
                    updatedAt: branchRecord.updatedAt,
                    type: branchRecord.type,
                    isPrimary: branchRecord.id == payload.conversation.primaryBranchID,
                    displayName: branchRecord.displayName
                )
                modelContext.insert(branch)
            }

            for turnRecord in payload.turns {
                let turn = Turn(
                    id: try mappedID(turnIDMap, sourceID: turnRecord.id, field: "turns.id"),
                    conversationID: newConversationID,
                    branchID: try mappedID(branchIDMap, sourceID: turnRecord.branchID, field: "turns.branchID"),
                    parentTurnID: try optionalMappedID(turnIDMap, sourceID: turnRecord.parentTurnID, field: "turns.parentTurnID"),
                    role: turnRecord.role,
                    createdAt: turnRecord.createdAt,
                    updatedAt: turnRecord.updatedAt,
                    deviceID: turnRecord.deviceID,
                    status: turnRecord.status,
                    contentPreview: turnRecord.contentPreview
                )
                modelContext.insert(turn)
            }

            for messagePartRecord in payload.messageParts {
                let messagePart = MessagePart(
                    id: try mappedID(messagePartIDMap, sourceID: messagePartRecord.id, field: "messageParts.id"),
                    turnID: try mappedID(turnIDMap, sourceID: messagePartRecord.turnID, field: "messageParts.turnID"),
                    ordinal: messagePartRecord.ordinal,
                    partType: messagePartRecord.partType,
                    text: messagePartRecord.text,
                    blobRef: messagePartRecord.blobRef,
                    metadataJSON: messagePartRecord.metadataJSON
                )
                modelContext.insert(messagePart)
            }

            for generationRunRecord in payload.generationRuns {
                let generationRun = GenerationRun(
                    id: try mappedID(generationRunIDMap, sourceID: generationRunRecord.id, field: "generationRuns.id"),
                    turnID: try mappedID(turnIDMap, sourceID: generationRunRecord.turnID, field: "generationRuns.turnID"),
                    modelProvider: generationRunRecord.modelProvider,
                    modelIdentifier: generationRunRecord.modelIdentifier,
                    startedAt: generationRunRecord.startedAt,
                    endedAt: generationRunRecord.endedAt,
                    finishReason: generationRunRecord.finishReason,
                    promptVersion: generationRunRecord.promptVersion,
                    inferenceProfile: generationRunRecord.inferenceProfile,
                    seed: generationRunRecord.seed,
                    deviceID: generationRunRecord.deviceID,
                    tokenCountInput: generationRunRecord.tokenCountInput,
                    tokenCountOutput: generationRunRecord.tokenCountOutput,
                    capturedThinkingText: generationRunRecord.capturedThinkingText
                )
                modelContext.insert(generationRun)
            }

            for checkpointRecord in payload.summaryCheckpoints {
                let checkpoint = SummaryCheckpoint(
                    id: try mappedID(checkpointIDMap, sourceID: checkpointRecord.id, field: "summaryCheckpoints.id"),
                    conversationID: newConversationID,
                    branchID: try mappedID(branchIDMap, sourceID: checkpointRecord.branchID, field: "summaryCheckpoints.branchID"),
                    anchorTurnID: try mappedID(turnIDMap, sourceID: checkpointRecord.anchorTurnID, field: "summaryCheckpoints.anchorTurnID"),
                    createdAt: checkpointRecord.createdAt,
                    summaryText: checkpointRecord.summaryText,
                    tokenEstimate: checkpointRecord.tokenEstimate,
                    modelIdentifier: checkpointRecord.modelIdentifier
                )
                modelContext.insert(checkpoint)
            }

            let importedTurns = try modelContext.fetch(
                FetchDescriptor<Turn>(predicate: #Predicate { $0.conversationID == newConversationID })
            )
            for turn in importedTurns {
                guard let sourceRecord = payload.turns.first(where: { turnIDMap[$0.id] == turn.id }) else {
                    continue
                }
                turn.generationRunID = try optionalMappedID(generationRunIDMap, sourceID: sourceRecord.generationRunID, field: "turns.generationRunID")
                turn.summaryCheckpointID = try optionalMappedID(checkpointIDMap, sourceID: sourceRecord.summaryCheckpointID, field: "turns.summaryCheckpointID")
            }

            for mergeRecordRecord in payload.mergeRecords {
                let mergeRecord = MergeRecord(
                    conversationID: newConversationID,
                    sourceBranchAID: try mappedID(branchIDMap, sourceID: mergeRecordRecord.sourceBranchAID, field: "mergeRecords.sourceBranchAID"),
                    sourceBranchBID: try mappedID(branchIDMap, sourceID: mergeRecordRecord.sourceBranchBID, field: "mergeRecords.sourceBranchBID"),
                    sourceHeadTurnAID: try optionalMappedID(turnIDMap, sourceID: mergeRecordRecord.sourceHeadTurnAID, field: "mergeRecords.sourceHeadTurnAID"),
                    sourceHeadTurnBID: try optionalMappedID(turnIDMap, sourceID: mergeRecordRecord.sourceHeadTurnBID, field: "mergeRecords.sourceHeadTurnBID"),
                    createdAt: mergeRecordRecord.createdAt,
                    strategy: mergeRecordRecord.strategy,
                    status: mergeRecordRecord.status,
                    mergedBranchID: try optionalMappedID(branchIDMap, sourceID: mergeRecordRecord.mergedBranchID, field: "mergeRecords.mergedBranchID"),
                    mergedTurnID: try optionalMappedID(turnIDMap, sourceID: mergeRecordRecord.mergedTurnID, field: "mergeRecords.mergedTurnID"),
                    explanation: mergeRecordRecord.explanation
                )
                modelContext.insert(mergeRecord)
            }

            try modelContext.save()
            return importedConversation
        } catch {
            modelContext.rollback()
            throw error
        }
    }

    private func upsertPayload(_ payload: ChatArchivePayload) throws -> Conversation {
        let payload = normalizedPayload(payload)
        let conversation = try fetchOrCreateConversation(payload.conversation)

        for record in payload.branches {
            let branch = try fetchOrCreateBranch(record)
            guard shouldApplyBranchRecord(record, to: branch) else {
                continue
            }
            branch.conversationID = record.conversationID
            branch.rootTurnID = record.rootTurnID
            branch.headTurnID = record.headTurnID
            branch.parentBranchID = record.parentBranchID
            branch.createdAt = record.createdAt
            branch.updatedAt = record.updatedAt
            branch.type = record.type
            branch.isPrimary = record.isPrimary
            branch.displayName = record.displayName
        }

        for record in payload.turns {
            let turn = try fetchOrCreateTurn(record)
            guard shouldApplyTurnRecord(record, to: turn) else {
                continue
            }
            turn.conversationID = record.conversationID
            turn.branchID = record.branchID
            turn.parentTurnID = record.parentTurnID
            turn.role = record.role
            turn.createdAt = record.createdAt
            turn.updatedAt = record.updatedAt
            turn.deviceID = record.deviceID
            turn.status = record.status
            turn.contentPreview = record.contentPreview
            turn.generationRunID = record.generationRunID
            turn.summaryCheckpointID = record.summaryCheckpointID
        }

        for record in payload.messageParts {
            let part = try fetchOrCreateMessagePart(record)
            guard shouldApplyMessagePartRecord(record, to: part) else {
                continue
            }
            part.turnID = record.turnID
            part.ordinal = record.ordinal
            part.partType = record.partType
            part.text = record.text
            part.blobRef = record.blobRef
            part.metadataJSON = record.metadataJSON
        }

        for record in payload.generationRuns {
            let run = try fetchOrCreateGenerationRun(record)
            guard shouldApplyGenerationRunRecord(record, to: run) else {
                continue
            }
            run.turnID = record.turnID
            run.modelProvider = record.modelProvider
            run.modelIdentifier = record.modelIdentifier
            run.startedAt = record.startedAt
            run.endedAt = record.endedAt
            run.finishReason = record.finishReason
            run.promptVersion = record.promptVersion
            run.inferenceProfile = record.inferenceProfile
            run.seed = record.seed
            run.deviceID = record.deviceID
            run.tokenCountInput = record.tokenCountInput
            run.tokenCountOutput = record.tokenCountOutput
            run.capturedThinkingText = record.capturedThinkingText
        }

        for record in payload.summaryCheckpoints {
            let checkpoint = try fetchOrCreateSummaryCheckpoint(record)
            guard shouldApplySummaryCheckpointRecord(record, to: checkpoint) else {
                continue
            }
            checkpoint.conversationID = record.conversationID
            checkpoint.branchID = record.branchID
            checkpoint.anchorTurnID = record.anchorTurnID
            checkpoint.createdAt = record.createdAt
            checkpoint.summaryText = record.summaryText
            checkpoint.tokenEstimate = record.tokenEstimate
            checkpoint.modelIdentifier = record.modelIdentifier
        }

        for record in payload.mergeRecords {
            let mergeRecord = try fetchOrCreateMergeRecord(record)
            guard shouldApplyMergeRecord(record, to: mergeRecord) else {
                continue
            }
            mergeRecord.conversationID = record.conversationID
            mergeRecord.sourceBranchAID = record.sourceBranchAID
            mergeRecord.sourceBranchBID = record.sourceBranchBID
            mergeRecord.sourceHeadTurnAID = record.sourceHeadTurnAID
            mergeRecord.sourceHeadTurnBID = record.sourceHeadTurnBID
            mergeRecord.createdAt = record.createdAt
            mergeRecord.strategy = record.strategy
            mergeRecord.status = record.status
            mergeRecord.mergedBranchID = record.mergedBranchID
            mergeRecord.mergedTurnID = record.mergedTurnID
            mergeRecord.explanation = record.explanation
        }

        if shouldApplyConversationRecord(payload.conversation, to: conversation) {
            conversation.title = payload.conversation.title
            conversation.createdAt = payload.conversation.createdAt
            conversation.updatedAt = payload.conversation.updatedAt
            conversation.primaryBranchID = payload.conversation.primaryBranchID
            conversation.lastSummaryID = payload.conversation.lastSummaryID
            conversation.archived = payload.conversation.archived
            conversation.pinned = payload.conversation.pinned
            conversation.schemaVersion = payload.conversation.schemaVersion
        }

        try modelContext.save()
        return conversation
    }

    private func normalizedPayload(_ payload: ChatArchivePayload) -> ChatArchivePayload {
        ChatArchivePayload(
            formatVersion: payload.formatVersion,
            exportedAt: payload.exportedAt,
            conversation: payload.conversation,
            branches: deduplicateRecords(payload.branches, by: \.id),
            turns: deduplicateRecords(payload.turns, by: \.id),
            messageParts: deduplicateRecords(payload.messageParts, by: \.id),
            generationRuns: deduplicateRecords(payload.generationRuns, by: \.id),
            summaryCheckpoints: deduplicateRecords(payload.summaryCheckpoints, by: \.id),
            mergeRecords: deduplicateRecords(payload.mergeRecords, by: \.id)
        )
    }

    private func deduplicateRecords<Record>(_ records: [Record], by id: KeyPath<Record, UUID>) -> [Record] {
        var recordsByID: [UUID: Record] = [:]
        var orderedIDs: [UUID] = []
        orderedIDs.reserveCapacity(records.count)

        for record in records {
            let recordID = record[keyPath: id]
            if recordsByID[recordID] == nil {
                orderedIDs.append(recordID)
            }
            recordsByID[recordID] = record
        }

        return orderedIDs.compactMap { recordsByID[$0] }
    }

    private func fetchOrCreateConversation(_ record: ChatArchivePayload.ConversationRecord) throws -> Conversation {
        let descriptor = FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == record.id })
        if let conversation = try modelContext.fetch(descriptor).first {
            return conversation
        }

        let conversation = Conversation(
            id: record.id,
            title: record.title,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            primaryBranchID: record.primaryBranchID,
            lastSummaryID: record.lastSummaryID,
            archived: record.archived,
            pinned: record.pinned,
            schemaVersion: record.schemaVersion
        )
        modelContext.insert(conversation)
        return conversation
    }

    private func fetchOrCreateBranch(_ record: ChatArchivePayload.BranchRecord) throws -> Branch {
        let branchID = record.id
        let descriptor = FetchDescriptor<Branch>(predicate: #Predicate { $0.id == branchID })
        if let branch = try modelContext.fetch(descriptor).first {
            return branch
        }

        let branch = Branch(
            id: record.id,
            conversationID: record.conversationID,
            rootTurnID: record.rootTurnID,
            headTurnID: record.headTurnID,
            parentBranchID: record.parentBranchID,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            type: record.type,
            isPrimary: record.isPrimary,
            displayName: record.displayName
        )
        modelContext.insert(branch)
        return branch
    }

    private func fetchOrCreateTurn(_ record: ChatArchivePayload.TurnRecord) throws -> Turn {
        let turnID = record.id
        let descriptor = FetchDescriptor<Turn>(predicate: #Predicate { $0.id == turnID })
        if let turn = try modelContext.fetch(descriptor).first {
            return turn
        }

        let turn = Turn(
            id: record.id,
            conversationID: record.conversationID,
            branchID: record.branchID,
            parentTurnID: record.parentTurnID,
            role: record.role,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt,
            deviceID: record.deviceID,
            status: record.status,
            contentPreview: record.contentPreview,
            generationRunID: record.generationRunID,
            summaryCheckpointID: record.summaryCheckpointID
        )
        modelContext.insert(turn)
        return turn
    }

    private func fetchOrCreateMessagePart(_ record: ChatArchivePayload.MessagePartRecord) throws -> MessagePart {
        let messagePartID = record.id
        let descriptor = FetchDescriptor<MessagePart>(predicate: #Predicate { $0.id == messagePartID })
        if let part = try modelContext.fetch(descriptor).first {
            return part
        }

        let part = MessagePart(
            id: record.id,
            turnID: record.turnID,
            ordinal: record.ordinal,
            partType: record.partType,
            text: record.text,
            blobRef: record.blobRef,
            metadataJSON: record.metadataJSON
        )
        modelContext.insert(part)
        return part
    }

    private func fetchOrCreateGenerationRun(_ record: ChatArchivePayload.GenerationRunRecord) throws -> GenerationRun {
        let runID = record.id
        let descriptor = FetchDescriptor<GenerationRun>(predicate: #Predicate { $0.id == runID })
        if let run = try modelContext.fetch(descriptor).first {
            return run
        }

        let run = GenerationRun(
            id: record.id,
            turnID: record.turnID,
            modelProvider: record.modelProvider,
            modelIdentifier: record.modelIdentifier,
            startedAt: record.startedAt,
            endedAt: record.endedAt,
            finishReason: record.finishReason,
            promptVersion: record.promptVersion,
            inferenceProfile: record.inferenceProfile,
            seed: record.seed,
            deviceID: record.deviceID,
            tokenCountInput: record.tokenCountInput,
            tokenCountOutput: record.tokenCountOutput
        )
        modelContext.insert(run)
        return run
    }

    private func fetchOrCreateSummaryCheckpoint(_ record: ChatArchivePayload.SummaryCheckpointRecord) throws -> SummaryCheckpoint {
        let checkpointID = record.id
        let descriptor = FetchDescriptor<SummaryCheckpoint>(predicate: #Predicate { $0.id == checkpointID })
        if let checkpoint = try modelContext.fetch(descriptor).first {
            return checkpoint
        }

        let checkpoint = SummaryCheckpoint(
            id: record.id,
            conversationID: record.conversationID,
            branchID: record.branchID,
            anchorTurnID: record.anchorTurnID,
            createdAt: record.createdAt,
            summaryText: record.summaryText,
            tokenEstimate: record.tokenEstimate,
            modelIdentifier: record.modelIdentifier
        )
        modelContext.insert(checkpoint)
        return checkpoint
    }

    private func fetchOrCreateMergeRecord(_ record: ChatArchivePayload.MergeRecordRecord) throws -> MergeRecord {
        let mergeRecordID = record.id
        let descriptor = FetchDescriptor<MergeRecord>(predicate: #Predicate { $0.id == mergeRecordID })
        if let mergeRecord = try modelContext.fetch(descriptor).first {
            return mergeRecord
        }

        let mergeRecord = MergeRecord(
            id: record.id,
            conversationID: record.conversationID,
            sourceBranchAID: record.sourceBranchAID,
            sourceBranchBID: record.sourceBranchBID,
            sourceHeadTurnAID: record.sourceHeadTurnAID,
            sourceHeadTurnBID: record.sourceHeadTurnBID,
            createdAt: record.createdAt,
            strategy: record.strategy,
            status: record.status,
            mergedBranchID: record.mergedBranchID,
            mergedTurnID: record.mergedTurnID,
            explanation: record.explanation
        )
        modelContext.insert(mergeRecord)
        return mergeRecord
    }

    private func shouldApplyConversationRecord(_ record: ChatArchivePayload.ConversationRecord, to conversation: Conversation) -> Bool {
        if hasAnyLocallyGeneratingTurn(conversationID: conversation.id) {
            return false
        }
        return record.updatedAt > conversation.updatedAt
    }

    private func shouldApplyBranchRecord(_ record: ChatArchivePayload.BranchRecord, to branch: Branch) -> Bool {
        guard branch.headTurnID == nil || !isLocallyGenerating(branchID: branch.id) else {
            return false
        }
        return record.updatedAt > branch.updatedAt
    }

    private func shouldApplyTurnRecord(_ record: ChatArchivePayload.TurnRecord, to turn: Turn) -> Bool {
        if turn.status == .generating || turn.status == .pending {
            return false
        }
        if record.updatedAt == turn.updatedAt, turnNeedsAuthoritativeRepair(turn, from: record) {
            return true
        }
        return record.updatedAt > turn.updatedAt
    }

    private func turnNeedsAuthoritativeRepair(_ turn: Turn, from record: ChatArchivePayload.TurnRecord) -> Bool {
        turn.conversationID != record.conversationID ||
        turn.branchID != record.branchID ||
        turn.parentTurnID != record.parentTurnID ||
        turn.role != record.role ||
        turn.status != record.status ||
        turn.deviceID != record.deviceID ||
        turn.contentPreview != record.contentPreview ||
        turn.generationRunID != record.generationRunID ||
        turn.summaryCheckpointID != record.summaryCheckpointID
    }

    private func isLocallyGenerating(branchID: UUID) -> Bool {
        let descriptor = FetchDescriptor<Turn>(predicate: #Predicate {
            $0.branchID == branchID
        })
        let turns = (try? modelContext.fetch(descriptor)) ?? []
        return turns.contains { $0.status == .generating || $0.status == .pending }
    }

    private func isLocallyGeneratingTurn(turnID: UUID) -> Bool {
        let descriptor = FetchDescriptor<Turn>(predicate: #Predicate { $0.id == turnID })
        guard let turn = try? modelContext.fetch(descriptor).first else {
            return false
        }
        return turn.status == .generating || turn.status == .pending
    }

    private func hasAnyLocallyGeneratingTurn(conversationID: UUID) -> Bool {
        let descriptor = FetchDescriptor<Turn>(predicate: #Predicate {
            $0.conversationID == conversationID
        })
        let turns = (try? modelContext.fetch(descriptor)) ?? []
        return turns.contains { $0.status == .generating || $0.status == .pending }
    }

    private func shouldApplyMessagePartRecord(_ record: ChatArchivePayload.MessagePartRecord, to part: MessagePart) -> Bool {
        if isLocallyGeneratingTurn(turnID: part.turnID) {
            return false
        }
        if part.text == nil, record.text != nil {
            return true
        }
        if part.blobRef == nil, record.blobRef != nil {
            return true
        }
        if part.metadataJSON == nil, record.metadataJSON != nil {
            return true
        }
        if part.ordinal != record.ordinal || part.partType != record.partType || part.turnID != record.turnID {
            return true
        }
        return part.text == nil && part.blobRef == nil && part.metadataJSON == nil
    }

    private func shouldApplyGenerationRunRecord(_ record: ChatArchivePayload.GenerationRunRecord, to run: GenerationRun) -> Bool {
        if isLocallyGeneratingTurn(turnID: run.turnID) {
            return false
        }
        return generationRunFreshness(record.startedAt, record.endedAt) >= generationRunFreshness(run.startedAt, run.endedAt)
    }

    private func shouldApplySummaryCheckpointRecord(
        _ record: ChatArchivePayload.SummaryCheckpointRecord,
        to checkpoint: SummaryCheckpoint
    ) -> Bool {
        record.createdAt >= checkpoint.createdAt
    }

    private func shouldApplyMergeRecord(_ record: ChatArchivePayload.MergeRecordRecord, to mergeRecord: MergeRecord) -> Bool {
        record.createdAt >= mergeRecord.createdAt
    }

    private func generationRunFreshness(_ startedAt: Date, _ endedAt: Date?) -> Date {
        endedAt ?? startedAt
    }

    private func importedTitle(for title: String) -> String {
        let existingTitles = (try? modelContext.fetch(FetchDescriptor<Conversation>()).map(\.title)) ?? []
        guard existingTitles.contains(title) else {
            return title
        }

        var candidate = "\(title) Imported"
        var suffix = 2
        while existingTitles.contains(candidate) {
            candidate = "\(title) Imported \(suffix)"
            suffix += 1
        }
        return candidate
    }

    private func sanitizedArchiveName(_ title: String) -> String {
        let cleaned = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let baseName = cleaned.isEmpty ? "Chat" : cleaned
        return "\(baseName).ncc"
    }

    private func mappedID(_ map: [UUID: UUID], sourceID: UUID, field: String) throws -> UUID {
        guard let mappedID = map[sourceID] else {
            throw ChatTransferError.invalidArchiveReference(field)
        }
        return mappedID
    }

    private func optionalMappedID(_ map: [UUID: UUID], sourceID: UUID?, field: String) throws -> UUID? {
        guard let sourceID else {
            return nil
        }
        return try mappedID(map, sourceID: sourceID, field: field)
    }
}
