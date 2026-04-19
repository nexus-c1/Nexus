import Foundation
import SwiftData

extension LocalConversationEngine {
    @MainActor
    func makeToolPersistenceBridge(generationRunID: UUID) -> ToolPersistenceBridge {
        ToolPersistenceBridge(
            start: { toolName, inputJSON in
                try await MainActor.run {
                    let toolCall = try store.startToolCall(
                        generationRunID: generationRunID,
                        toolName: toolName,
                        inputJSON: inputJSON
                    )
                    let _ = try? AuditHistoryStore(modelContext: modelContext).startToolCall(
                        id: toolCall.id,
                        toolName: toolName,
                        requestPayload: AuditHistoryStore.prettyJSONString(from: inputJSON) ?? "<empty>"
                    )
                    return toolCall.id
                }
            },
            complete: { toolCallID, status, outputJSON, errorCode, errorText, resultSummary in
                try await MainActor.run {
                    try store.completeToolCall(
                        toolCallID: toolCallID,
                        status: status,
                        outputJSON: outputJSON,
                        errorCode: errorCode,
                        errorText: errorText,
                        resultSummary: resultSummary
                    )
                    let responsePayload = AuditHistoryStore.prettyJSONString(from: outputJSON) ?? resultSummary
                    let auditStatus: AuditHistoryStatus = switch status {
                    case .running:
                        .running
                    case .completed:
                        .completed
                    case .failed:
                        .failed
                    }
                    try? AuditHistoryStore(modelContext: modelContext).completeEntry(
                        id: toolCallID,
                        status: auditStatus,
                        responsePayload: responsePayload,
                        errorText: errorText
                    )
                }
            },
            record: { toolName, inputJSON, status, outputJSON, errorCode, errorText, resultSummary in
                try await MainActor.run {
                    let toolCallID = UUID()
                    let toolCall = ToolCall(
                        id: toolCallID,
                        generationRunID: generationRunID,
                        toolName: toolName,
                        invokedAt: .now,
                        completedAt: .now,
                        inputJSON: inputJSON,
                        status: status
                    )
                    modelContext.insert(toolCall)
                    modelContext.insert(
                        ToolResult(
                            toolCallID: toolCallID,
                            outputJSON: outputJSON,
                            errorCode: errorCode,
                            errorText: errorText,
                            resultSummary: resultSummary
                        )
                    )

                    let responsePayload = AuditHistoryStore.prettyJSONString(from: outputJSON) ?? resultSummary
                    let auditStatus: AuditHistoryStatus = switch status {
                    case .running:
                        .running
                    case .completed:
                        .completed
                    case .failed:
                        .failed
                    }
                    modelContext.insert(
                        AuditHistoryEntry(
                            id: toolCallID,
                            kind: .tool,
                            title: "Tool Execution",
                            providerOrToolName: toolName,
                            startedAt: toolCall.invokedAt,
                            completedAt: toolCall.completedAt,
                            status: auditStatus,
                            requestPayload: AuditHistoryStore.prettyJSONString(from: inputJSON) ?? "<empty>",
                            responsePayload: responsePayload,
                            errorText: errorText
                        )
                    )
                    try modelContext.save()
                    return toolCallID
                }
            }
        )
    }

    @MainActor
    func makeAppToolBridge(
        conversationID: UUID,
        assistantTurnID: UUID,
        transcript: [ProjectedTurn],
        generationRunID: UUID,
        shellCommandApprovalStore: ShellCommandApprovalStore
    ) -> AppToolBridge {
        let persistence = makeToolPersistenceBridge(generationRunID: generationRunID)
        let toolConfiguration = resolvedToolConfiguration(conversationID: conversationID)
        let skillConfiguration = resolvedSkillConfiguration()
        let shellUserHomeDirectoryPath = resolvedShellUserHomeDirectoryPath()
        let transcriptEntries = transcript.map { turn in
            ToolTranscriptEntry(
                roleLabel: turn.role.rawValue.capitalized,
                text: turn.displayText
            )
        }
        return AppToolBridge(
            transcript: transcriptEntries,
            persistence: persistence,
            toolConfiguration: toolConfiguration,
            skillConfiguration: skillConfiguration,
            shellCommandUserHomeDirectoryPath: shellUserHomeDirectoryPath,
            shellCommandContextDescription: "The interactive macOS user home directory is \(shellUserHomeDirectoryPath). Prefer absolute paths under that directory instead of relying on ~ when resolving user files.",
            executeWalletTool: { request in
                try await MainActor.run {
                    let service = WalletPassGenerationService(modelContext: modelContext)
                    return try service.execute(
                        request: request,
                        configuration: toolConfiguration
                    )
                }
            },
            authorizeShellCommand: { command, summary, suggestedPrefixRule in
                try await shellCommandApprovalStore.requestApproval(
                    command: command,
                    summary: summary,
                    suggestedPrefixRule: suggestedPrefixRule
                )
            },
            memory: { action, scope, entryID, title, content in
                try await MainActor.run {
                    try performMemoryAction(
                        conversationID: conversationID,
                        action: action,
                        scope: scope,
                        entryID: entryID,
                        title: title,
                        content: content
                    )
                }
            },
            projectContext: {
                try await MainActor.run {
                    try projectContextReport(
                        conversationID: conversationID,
                        toolConfiguration: toolConfiguration
                    )
                }
            },
            workspaceBrowser: { action, projectID, conversationIDValue, scope, query, sortBy, ascending, limit, turnCount in
                try await MainActor.run {
                    try performWorkspaceBrowserAction(
                        currentConversationID: conversationID,
                        action: action,
                        projectID: projectID,
                        conversationID: conversationIDValue,
                        scope: scope,
                        query: query,
                        sortBy: sortBy,
                        ascending: ascending,
                        limit: limit,
                        turnCount: turnCount
                    )
                }
            },
            workspaceFileLink: { path, title in
                try await MainActor.run {
                    try performWorkspaceFileLinkAction(
                        conversationID: conversationID,
                        path: path,
                        title: title
                    )
                }
            },
            renderMarkdownPDF: { request in
                let (workspaceURL, exportSettings) = try await MainActor.run {
                    let conversation = try fetchConversationForProjectContext(id: conversationID)
                    guard let project = try resolvedProjectForMemory(from: conversation) else {
                        throw ProjectFileToolError.missingProject
                    }
                    let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
                    let workspaceURL = ProjectWorkspaceService().descriptor(for: project).projectDirectoryURL
                    return (workspaceURL, MarkdownPDFExportSettingsResolver.resolve(from: settings))
                }
                let result = try await MarkdownPDFRenderService.render(
                    request: request,
                    workspaceURL: workspaceURL,
                    settings: exportSettings
                )
                try await MainActor.run {
                    try store.appendAttachments(
                        turnID: assistantTurnID,
                        attachments: [result.attachment]
                    )
                }
                return result
            },
            renameConversation: { proposedTitle in
                try await MainActor.run {
                    let descriptor = FetchDescriptor<Conversation>(
                        predicate: #Predicate { $0.id == conversationID }
                    )
                    guard let conversation = try modelContext.fetch(descriptor).first else {
                        throw ConversationDataError.conversationNotFound(conversationID)
                    }
                    let titleService = ConversationTitleService(modelContext: modelContext)
                    try titleService.renameConversation(
                        conversation,
                        to: proposedTitle,
                        source: .tool
                    )
                    return conversation.title
                }
            },
            projectFile: { request in
                try await MainActor.run {
                    try performProjectFileToolAction(
                        conversationID: conversationID,
                        request: request,
                        toolConfiguration: toolConfiguration
                    )
                }
            },
            appendTurnAttachments: { turnID, attachments in
                try await MainActor.run {
                    try store.appendAttachments(turnID: turnID, attachments: attachments)
                }
            },
            readSkill: { requestedName in
                try await MainActor.run {
                    let normalizedName = requestedName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard normalizedName.isEmpty == false else {
                        throw ModelServiceError.httpFailure(0, "No skill name was provided.")
                    }

                    let descriptor = FetchDescriptor<WorkshopSkillPackage>()
                    let packages = try modelContext.fetch(descriptor)
                    guard let package = resolvedSkillPackage(named: normalizedName, from: packages) else {
                        let availableNames = availableSkillNames(from: packages)
                        let message = availableNames.isEmpty
                            ? "That skill is not available because no enabled skills are installed."
                            : "That skill is not available. Available skills: \(availableNames)."
                        throw ModelServiceError.httpFailure(0, message)
                    }

                    let displayName = package.nickname.isEmpty ? package.name : package.nickname
                    return """
                    Skill: \(displayName)
                    Identifier: \(package.name)

                    \(package.skillText)
                    """
                }
            }
        )
    }

    @MainActor
    func automaticContextBlocks(
        conversationID: UUID,
        toolConfiguration: AgentToolConfiguration
    ) -> [ModelPromptContextBlock] {
        guard toolConfiguration.automaticContextEnabled else {
            return []
        }

        let candidateBlocks = [
            projectContextPromptBlock(
                conversationID: conversationID,
                toolConfiguration: toolConfiguration
            )
        ].compactMap { $0 } + memoryContextBlocks(
            conversationID: conversationID,
            toolConfiguration: toolConfiguration
        )

        return fittedContextBlocks(
            candidateBlocks,
            maximumCharacters: toolConfiguration.automaticContextMaxCharacters
        )
    }

    @MainActor
    func projectContextPromptBlock(
        conversationID: UUID,
        toolConfiguration: AgentToolConfiguration
    ) -> ModelPromptContextBlock? {
        let toolHint = toolConfiguration.isEnabled(.projectContext)
            ? "- Use the `projectContext` tool when you need the current project's detailed summary, workspace files, or sibling project conversations."
            : "- The project-context tool is disabled in settings, so rely on the compact project facts in this prompt unless the user enables it."
        do {
            let conversation = try fetchConversationForProjectContext(id: conversationID)
            guard let projectID = conversation.projectID else {
                return ModelPromptContextBlock(
                    title: "Current project context",
                    content: """
                    - This conversation is standalone and is not attached to a managed project workspace.
                    - No project summary, file list, or sibling project conversations are available.
                    \(toolHint)
                    """
                )
            }

            let project = try fetchProjectForProjectContext(id: projectID)
            let relatedConversations = try fetchProjectConversations(projectID: project.id)
            let descriptor = ProjectWorkspaceService().descriptor(for: project)
            let summary = ((try? ProjectWorkspaceService().readSummary(for: project)) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let summaryExcerpt = summary.isEmpty
                ? "No summary yet."
                : summarizeProjectText(summary, limit: toolConfiguration.automaticContextProjectSummaryCharacterLimit)

            return ModelPromptContextBlock(
                title: "Current project context",
                content: """
                - This conversation belongs to the project "\(project.title)".
                - Storage: \(project.storageDomain.displayName).
                - Workspace folder: \(descriptor.folderName).
                - Project conversations currently linked: \(relatedConversations.count).
                - System memory policy: \(project.allowsSystemMemoryContext ? "shared with system memory" : "isolated to project-only memory").
                - Project summary excerpt: \(summaryExcerpt)
                \(toolHint)
                """
            )
        } catch {
            return ModelPromptContextBlock(
                title: "Current project context",
                content: """
                - Project context could not be loaded for this conversation.
                \(toolHint)
                """
            )
        }
    }

    @MainActor
    func memoryContextBlocks(
        conversationID: UUID,
        toolConfiguration: AgentToolConfiguration
    ) -> [ModelPromptContextBlock] {
        do {
            let conversation = try fetchConversationForProjectContext(id: conversationID)
            let project = try resolvedProjectForMemory(from: conversation)
            let snapshot = try MemoryContextService().snapshot(for: project)
            var blocks = [ModelPromptContextBlock]()
            if let systemBlock = renderedMemoryContextBlock(
                title: "System memory",
                entries: snapshot.systemEntries,
                emptyText: "No system memory entries are stored.",
                entryLimit: toolConfiguration.automaticContextMemoryEntryLimit,
                contentCharacterLimit: toolConfiguration.automaticContextMemoryEntryCharacterLimit
            ) {
                blocks.append(systemBlock)
            }
            if let project {
                let projectTitle = "Project memory"
                if let projectBlock = renderedMemoryContextBlock(
                    title: projectTitle,
                    entries: snapshot.projectEntries,
                    emptyText: "No project memory entries are stored.",
                    entryLimit: toolConfiguration.automaticContextMemoryEntryLimit,
                    contentCharacterLimit: toolConfiguration.automaticContextMemoryEntryCharacterLimit
                ) {
                    let content = project.allowsSystemMemoryContext
                        ? projectBlock.content
                        : "This project is isolated from system memory.\n\n\(projectBlock.content)"
                    blocks.append(
                        ModelPromptContextBlock(
                            title: "\(projectTitle) for \(project.title)",
                            content: content
                        )
                    )
                }
            }
            return blocks
        } catch {
            return [
                ModelPromptContextBlock(
                    title: "Memory context",
                    content: "Memory could not be loaded for this conversation."
                )
            ]
        }
    }

    @MainActor
    func projectContextReport(
        conversationID: UUID,
        toolConfiguration: AgentToolConfiguration
    ) throws -> String {
        let conversation = try fetchConversationForProjectContext(id: conversationID)
        guard let projectID = conversation.projectID else {
            return """
            Project status: Standalone conversation

            This conversation is not attached to a managed project workspace.
            There is no project summary, workspace file list, or linked sub-conversation list for it.
            """
        }

        let project = try fetchProjectForProjectContext(id: projectID)
        let workspaceService = ProjectWorkspaceService()
        let snapshot = try workspaceService.snapshot(for: project)
        let relatedConversations = try fetchProjectConversations(projectID: project.id)
        let limitedFiles = Array(snapshot.fileEntries.prefix(toolConfiguration.projectContextDefaultFileLimit))
        let limitedConversations = Array(relatedConversations.prefix(toolConfiguration.projectContextDefaultConversationLimit))
        let summaryText = snapshot.summaryText.trimmingCharacters(in: .whitespacesAndNewlines)

        let fileLines = limitedFiles.isEmpty
            ? "No workspace files found."
            : limitedFiles.map { entry in
                "- \((entry.isDirectory ? "[Folder]" : "[File]")) \(entry.relativePath)"
            }.joined(separator: "\n")

        let conversationLines = limitedConversations.isEmpty
            ? "No project conversations found."
            : limitedConversations.map { relatedConversation in
                let currentMarker = relatedConversation.id == conversationID ? " (current)" : ""
                return "- \(relatedConversation.title)\(currentMarker) | updated \(relatedConversation.updatedAt.formatted(date: .abbreviated, time: .shortened))"
            }.joined(separator: "\n")

        let summaryBlock: String
        if toolConfiguration.projectContextIncludeSummaryByDefault {
            summaryBlock = """

            Summary:
            \(summaryText.isEmpty ? "No summary yet." : summaryText)
            """
        } else {
            summaryBlock = ""
        }

        let omittedFileCount = max(snapshot.fileEntries.count - limitedFiles.count, 0)
        let omittedConversationCount = max(relatedConversations.count - limitedConversations.count, 0)

        return """
        Project status: Attached to project

        Project: \(project.title)
        Slug: \(project.slug)
        Storage: \(project.storageDomain.displayName)
        Workspace folder: \(snapshot.descriptor.folderName)
        Workspace path: \(snapshot.descriptor.projectDirectoryURL.path(percentEncoded: false))
        Summary file: \(snapshot.descriptor.summaryFileURL.lastPathComponent)
        Workspace file count: \(snapshot.fileEntries.count)
        Project conversation count: \(relatedConversations.count)\(summaryBlock)

        Workspace files:
        \(fileLines)
        \(omittedFileCount > 0 ? "\n- \(omittedFileCount) more file entries omitted by settings." : "")

        Project conversations:
        \(conversationLines)
        \(omittedConversationCount > 0 ? "\n- \(omittedConversationCount) more conversations omitted by settings." : "")
        """
    }
}
