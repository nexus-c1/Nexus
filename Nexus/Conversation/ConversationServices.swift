import Foundation
import SwiftData
import UniformTypeIdentifiers


struct SwiftDataConversationStore: ConversationStore {
    let modelContext: ModelContext
    let deviceID: String
    private let fileManager = FileManager.default

    @discardableResult
    func createProject(title: String) throws -> Project {
        let normalizedTitle = normalized(text: title)
        guard normalizedTitle.isEmpty == false else {
            throw ProjectWorkspaceError.invalidProjectTitle
        }

        let now = Date()
        let workspace = try ProjectWorkspaceService().createWorkspace(forProjectTitle: normalizedTitle)
        let project = Project(
            title: normalizedTitle,
            slug: workspace.slug,
            createdAt: now,
            updatedAt: now,
            storageDomain: workspace.storageDomain,
            workspaceFolderName: workspace.folderName,
            workspaceRootPath: workspace.projectDirectoryURL.path(percentEncoded: false),
            summaryFileName: workspace.summaryFileURL.lastPathComponent,
            memoryFileName: workspace.memoryFileURL.lastPathComponent,
            allowsSystemMemoryContext: true
        )

        modelContext.insert(project)
        do {
            try modelContext.save()
            return project
        } catch {
            try? FileManager.default.removeItem(at: workspace.projectDirectoryURL)
            throw error
        }
    }

    @discardableResult
    func createConversation(
        title: String? = nil,
        projectID: UUID? = nil,
        toolAccessMode: ConversationToolAccessMode? = nil,
        toolCallLimit: Int? = nil
    ) throws -> Conversation {
        let now = Date()
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let conversationTitle = trimmedTitle?.isEmpty == false ? trimmedTitle! : AppLocalization.defaultConversationTitle
        if let projectID {
            _ = try fetchProject(id: projectID)
        }

        let conversation = Conversation(
            projectID: projectID,
            title: conversationTitle,
            createdAt: now,
            updatedAt: now,
            toolAccessMode: toolAccessMode,
            toolCallLimit: toolCallLimit
        )
        let branch = Branch(
            conversationID: conversation.id,
            createdAt: now,
            updatedAt: now,
            type: .normal,
            isPrimary: true,
            displayName: AppLocalization.defaultPrimaryBranchName
        )

        conversation.primaryBranchID = branch.id

        modelContext.insert(conversation)
        modelContext.insert(branch)
        try modelContext.save()

        return conversation
    }

    @discardableResult
    func appendTurn(
        conversationID: UUID,
        branchID: UUID,
        role: TurnRole,
        text: String,
        attachments: [ConversationAttachment] = [],
        status: TurnStatus = .complete
    ) throws -> Turn {
        let normalizedText = normalized(text: text)
        guard !normalizedText.isEmpty || attachments.isEmpty == false else {
            throw ConversationDataError.emptyTurnText
        }

        let branch = try fetchBranch(id: branchID, conversationID: conversationID)
        let conversation = try fetchConversation(id: conversationID)
        let now = Date()
        let renderedText = ConversationAttachment.renderedTranscriptText(
            message: normalizedText,
            attachments: attachments
        )
        let turn = Turn(
            conversationID: conversationID,
            branchID: branchID,
            parentTurnID: branch.headTurnID,
            role: role,
            createdAt: now,
            updatedAt: now,
            deviceID: deviceID,
            status: status,
            contentPreview: preview(for: renderedText)
        )

        modelContext.insert(turn)
        let archivedAttachments = try archivedAttachments(
            attachments,
            conversationID: conversationID,
            turnID: turn.id
        )
        for part in messageParts(
            turnID: turn.id,
            text: normalizedText,
            attachments: archivedAttachments
        ) {
            modelContext.insert(part)
        }
        updateBranchAndConversation(
            branch: branch,
            conversation: conversation,
            turnID: turn.id,
            role: role,
            preview: preview(for: renderedText),
            updatedAt: now
        )
        try modelContext.save()

        return turn
    }

    @discardableResult
    func createAssistantTurn(
        conversationID: UUID,
        branchID: UUID,
        placeholderText: String = AppLocalization.thinkingPlaceholderToken
    ) throws -> Turn {
        try appendTurn(
            conversationID: conversationID,
            branchID: branchID,
            role: .assistant,
            text: placeholderText,
            attachments: [],
            status: .pending
        )
    }

    func updateTurnStatus(turnID: UUID, status: TurnStatus) throws {
        let turn = try fetchTurn(id: turnID)
        turn.status = status
        turn.updatedAt = .now

        let branch = try fetchBranch(id: turn.branchID, conversationID: turn.conversationID)
        let conversation = try fetchConversation(id: turn.conversationID)
        let now = Date()
        branch.updatedAt = now
        conversation.updatedAt = now

        try modelContext.save()
    }

    func replaceTurnContent(
        turnID: UUID,
        text: String,
        status: TurnStatus,
        attachments: [ConversationAttachment]? = nil
    ) throws {
        let normalizedText = normalized(text: text)
        guard !normalizedText.isEmpty else {
            throw ConversationDataError.emptyTurnText
        }

        let turn = try fetchTurn(id: turnID)
        let conversation = try fetchConversation(id: turn.conversationID)
        let now = Date()
        turn.contentPreview = preview(for: normalizedText)
        turn.status = status
        turn.updatedAt = now

        let descriptor = FetchDescriptor<MessagePart>(
            predicate: #Predicate { $0.turnID == turnID }
        )
        let parts = try modelContext.fetch(descriptor)
        let resolvedAttachments = attachments ?? extractAttachments(from: parts.sorted { $0.ordinal < $1.ordinal })
        for part in parts {
            modelContext.delete(part)
        }

        let archivedAttachments = try archivedAttachments(
            resolvedAttachments,
            conversationID: conversation.id,
            turnID: turn.id
        )
        for replacement in messageParts(
            turnID: turn.id,
            text: normalizedText,
            attachments: archivedAttachments
        ) {
            modelContext.insert(replacement)
        }

        let branch = try fetchBranch(id: turn.branchID, conversationID: turn.conversationID)
        branch.updatedAt = now
        conversation.updatedAt = now

        try modelContext.save()
    }

    func appendAttachments(
        turnID: UUID,
        attachments: [ConversationAttachment]
    ) throws {
        guard !attachments.isEmpty else {
            return
        }

        let turn = try fetchTurn(id: turnID)
        let descriptor = FetchDescriptor<MessagePart>(
            predicate: #Predicate { $0.turnID == turnID }
        )
        let existingParts = try modelContext.fetch(descriptor)
        let sortedParts = existingParts.sorted { $0.ordinal < $1.ordinal }
        let existingAttachments = extractAttachments(from: sortedParts)
        let existingText = sortedParts
            .filter { $0.partType != .attachment }
            .compactMap(\.text)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let mergedAttachments = existingAttachments + attachments
        try replaceTurnContent(
            turnID: turnID,
            text: existingText.isEmpty ? turn.contentPreview : existingText,
            status: turn.status,
            attachments: mergedAttachments
        )
    }

    private func extractAttachments(from parts: [MessagePart]) -> [ConversationAttachment] {
        let decoder = JSONDecoder()
        return parts.compactMap { part in
            guard let metadataJSON = part.metadataJSON else { return nil }
            return try? decoder.decode(ConversationAttachment.self, from: metadataJSON)
        }
    }

    private func messageParts(
        turnID: UUID,
        text: String,
        attachments: [ConversationAttachment]
    ) -> [MessagePart] {
        var parts: [MessagePart] = []
        var ordinal = 0

        if text.isEmpty == false {
            parts.append(
                MessagePart(
                    turnID: turnID,
                    ordinal: ordinal,
                    partType: .text,
                    text: text
                )
            )
            ordinal += 1
        }

        if attachments.isEmpty == false {
            let heading = text.isEmpty
                ? AppLocalization.string("Attachments", default: "Attachments") + ":\n"
                : "\n\n" + AppLocalization.string("Attachments", default: "Attachments") + ":\n"
            parts.append(
                MessagePart(
                    turnID: turnID,
                    ordinal: ordinal,
                    partType: .attachment,
                    text: heading
                )
            )
            ordinal += 1
        }

        let encoder = JSONEncoder()
        for attachment in attachments {
            let metadataJSON = try? encoder.encode(attachment)
            parts.append(
                MessagePart(
                    turnID: turnID,
                    ordinal: ordinal,
                    partType: .attachment,
                    text: attachment.summaryLine + "\n",
                    blobRef: attachment.resolvedPath,
                    metadataJSON: metadataJSON
                )
            )
            ordinal += 1
        }

        return parts
    }

    private func archivedAttachments(
        _ attachments: [ConversationAttachment],
        conversationID: UUID,
        turnID: UUID
    ) throws -> [ConversationAttachment] {
        try attachments.map { attachment in
            try archivedAttachment(attachment, conversationID: conversationID, turnID: turnID)
        }
    }

    private func archivedAttachment(
        _ attachment: ConversationAttachment,
        conversationID: UUID,
        turnID: UUID
    ) throws -> ConversationAttachment {
        let sourceURL = attachment.fileURL.standardizedFileURL
        let turnArchiveDirectoryURL = try attachmentArchiveDirectoryURL(
            conversationID: conversationID,
            turnID: turnID
        )
        let archiveDirectoryURL = turnArchiveDirectoryURL
            .appending(path: attachment.id.uuidString, directoryHint: .isDirectory)
        try fileManager.createDirectory(at: archiveDirectoryURL, withIntermediateDirectories: true)

        if sourceURL.path(percentEncoded: false).hasPrefix(archiveDirectoryURL.path(percentEncoded: false)) {
            return refreshedAttachmentMetadata(for: attachment, at: sourceURL)
        }

        let destinationURL = archiveDirectoryURL.appending(path: preservedAttachmentFileName(for: attachment), directoryHint: .notDirectory)
        if fileManager.fileExists(atPath: destinationURL.path(percentEncoded: false)) == false {
            try fileManager.copyItem(at: sourceURL, to: destinationURL)
        }

        var archived = refreshedAttachmentMetadata(for: attachment, at: destinationURL)
        archived = ConversationAttachment(
            id: attachment.id,
            displayName: attachment.displayName,
            resolvedPath: destinationURL.path(percentEncoded: false),
            projectRelativePath: nil,
            fileSizeBytes: archived.fileSizeBytes,
            contentType: archived.contentType ?? attachment.contentType
        )
        return archived
    }

    private func refreshedAttachmentMetadata(
        for attachment: ConversationAttachment,
        at url: URL
    ) -> ConversationAttachment {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
        return ConversationAttachment(
            id: attachment.id,
            displayName: attachment.displayName,
            resolvedPath: url.path(percentEncoded: false),
            projectRelativePath: attachment.projectRelativePath,
            fileSizeBytes: values?.fileSize.map(Int64.init) ?? attachment.fileSizeBytes,
            contentType: values?.contentType?.identifier ?? attachment.contentType
        )
    }

    private func attachmentArchiveDirectoryURL(
        conversationID: UUID,
        turnID: UUID
    ) throws -> URL {
        let applicationSupportURL = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let bundleFolderName = Bundle.main.bundleIdentifier ?? "Nexus"
        let archiveDirectoryURL = applicationSupportURL
            .appending(path: bundleFolderName, directoryHint: .isDirectory)
            .appending(path: "ConversationAttachmentArchive", directoryHint: .isDirectory)
            .appending(path: conversationID.uuidString, directoryHint: .isDirectory)
            .appending(path: turnID.uuidString, directoryHint: .isDirectory)
        try fileManager.createDirectory(at: archiveDirectoryURL, withIntermediateDirectories: true)
        return archiveDirectoryURL
    }

    private func preservedAttachmentFileName(for attachment: ConversationAttachment) -> String {
        let candidate = URL(fileURLWithPath: attachment.displayName).lastPathComponent
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "attachment" : trimmed
    }

    @discardableResult
    func startGenerationRun(
        turnID: UUID,
        modelProvider: String,
        modelIdentifier: String,
        promptVersion: String,
        inferenceProfile: String,
        seed: UInt64? = nil
    ) throws -> GenerationRun {
        let turn = try fetchTurn(id: turnID)
        let run = GenerationRun(
            turnID: turnID,
            modelProvider: modelProvider,
            modelIdentifier: modelIdentifier,
            promptVersion: promptVersion,
            inferenceProfile: inferenceProfile,
            seed: seed,
            deviceID: turn.deviceID
        )

        turn.generationRunID = run.id
        turn.updatedAt = .now
        modelContext.insert(run)
        try modelContext.save()

        return run
    }

    func completeGenerationRun(
        runID: UUID,
        finishReason: FinishReason,
        tokenCountInput: Int? = nil,
        tokenCountOutput: Int? = nil
    ) throws {
        let run = try fetchGenerationRun(id: runID)
        let turn = try fetchTurn(id: run.turnID)
        let conversation = try fetchConversation(id: turn.conversationID)
        let branch = try fetchBranch(id: turn.branchID, conversationID: turn.conversationID)
        let now = Date()

        run.endedAt = now
        run.finishReason = finishReason
        run.tokenCountInput = tokenCountInput
        run.tokenCountOutput = tokenCountOutput
        turn.updatedAt = now
        branch.updatedAt = now
        conversation.updatedAt = now

        try modelContext.save()
    }

    func updateGenerationRunThinkingText(
        runID: UUID,
        thinkingText: String?
    ) throws {
        let run = try fetchGenerationRun(id: runID)
        let normalized = thinkingText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        run.capturedThinkingText = normalized.isEmpty ? nil : normalized
        try modelContext.save()
    }

    @discardableResult
    func startToolCall(
        generationRunID: UUID,
        toolName: String,
        inputJSON: Data
    ) throws -> ToolCall {
        _ = try fetchGenerationRun(id: generationRunID)
        let toolCall = ToolCall(
            generationRunID: generationRunID,
            toolName: toolName,
            inputJSON: inputJSON
        )
        modelContext.insert(toolCall)
        try modelContext.save()
        return toolCall
    }

    func completeToolCall(
        toolCallID: UUID,
        status: ToolCallStatus,
        outputJSON: Data?,
        errorCode: String?,
        errorText: String?,
        resultSummary: String?
    ) throws {
        let toolCall = try fetchToolCall(id: toolCallID)
        toolCall.completedAt = .now
        toolCall.status = status

        let descriptor = FetchDescriptor<ToolResult>(
            predicate: #Predicate { $0.toolCallID == toolCallID }
        )
        let result = try modelContext.fetch(descriptor).first ?? {
            let created = ToolResult(toolCallID: toolCallID)
            modelContext.insert(created)
            return created
        }()

        result.outputJSON = outputJSON
        result.errorCode = errorCode
        result.errorText = errorText
        result.resultSummary = resultSummary

        try modelContext.save()
    }

    @discardableResult
    func createSummaryCheckpoint(
        conversationID: UUID,
        branchID: UUID,
        anchorTurnID: UUID,
        summaryText: String,
        tokenEstimate: Int,
        modelIdentifier: String
    ) throws -> SummaryCheckpoint {
        let normalizedSummary = normalized(text: summaryText)
        guard !normalizedSummary.isEmpty else {
            throw ConversationDataError.emptyTurnText
        }

        let conversation = try fetchConversation(id: conversationID)
        let branch = try fetchBranch(id: branchID, conversationID: conversationID)
        let turn = try fetchTurn(id: anchorTurnID)
        guard turn.conversationID == conversationID, turn.branchID == branchID else {
            throw ConversationDataError.invalidContinuationHead(turnID: anchorTurnID, branchID: branchID)
        }
        let checkpoint = SummaryCheckpoint(
            conversationID: conversationID,
            branchID: branchID,
            anchorTurnID: anchorTurnID,
            summaryText: normalizedSummary,
            tokenEstimate: tokenEstimate,
            modelIdentifier: modelIdentifier
        )
        let now = Date()

        conversation.lastSummaryID = checkpoint.id
        conversation.updatedAt = now
        branch.updatedAt = now
        turn.summaryCheckpointID = checkpoint.id
        turn.updatedAt = now

        modelContext.insert(checkpoint)
        try modelContext.save()

        return checkpoint
    }

    private func updateBranchAndConversation(
        branch: Branch,
        conversation: Conversation,
        turnID: UUID,
        role: TurnRole,
        preview: String,
        updatedAt: Date
    ) {
        if branch.rootTurnID == nil {
            branch.rootTurnID = turnID
        }
        branch.headTurnID = turnID
        branch.updatedAt = updatedAt

        conversation.updatedAt = updatedAt
    }

    private func normalized(text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func preview(for text: String) -> String {
        String(text.prefix(120))
    }

    private func fetchConversation(id: UUID) throws -> Conversation {
        let descriptor = FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == id })
        guard let conversation = try modelContext.fetch(descriptor).first else {
            throw ConversationDataError.conversationNotFound(id)
        }
        return conversation
    }

    private func fetchProject(id: UUID) throws -> Project {
        let descriptor = FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })
        guard let project = try modelContext.fetch(descriptor).first else {
            throw ConversationDataError.projectNotFound(id)
        }
        return project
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

    private func fetchTurn(id: UUID) throws -> Turn {
        let descriptor = FetchDescriptor<Turn>(predicate: #Predicate { $0.id == id })
        guard let turn = try modelContext.fetch(descriptor).first else {
            throw ConversationDataError.turnNotFound(id)
        }
        return turn
    }

    private func fetchGenerationRun(id: UUID) throws -> GenerationRun {
        let descriptor = FetchDescriptor<GenerationRun>(predicate: #Predicate { $0.id == id })
        guard let run = try modelContext.fetch(descriptor).first else {
            throw ConversationDataError.generationRunNotFound(id)
        }
        return run
    }

    private func fetchToolCall(id: UUID) throws -> ToolCall {
        let descriptor = FetchDescriptor<ToolCall>(predicate: #Predicate { $0.id == id })
        guard let toolCall = try modelContext.fetch(descriptor).first else {
            throw ConversationDataError.toolCallNotFound(id)
        }
        return toolCall
    }
}
