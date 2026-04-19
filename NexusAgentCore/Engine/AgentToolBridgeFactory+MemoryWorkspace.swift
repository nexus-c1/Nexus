import Foundation
import SwiftData

extension LocalConversationEngine {
    @MainActor
    func performMemoryAction(
        conversationID: UUID,
        action: String,
        scope: String,
        entryID: String?,
        title: String?,
        content: String?
    ) throws -> String {
        let normalizedAction = action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedScope = scope.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let conversation = try fetchConversationForProjectContext(id: conversationID)
        let project = try resolvedProjectForMemory(from: conversation)
        let service = MemoryContextService()
        let resolvedScope = try resolveMemoryScope(requestedScope: normalizedScope, project: project)

        switch normalizedAction {
        case "list", "read":
            return try memoryListReport(service: service, scope: resolvedScope, project: project)
        case "view":
            return try memoryViewReport(
                service: service,
                scope: resolvedScope,
                project: project,
                entryID: entryID,
                title: title
            )
        case "add", "append":
            guard let title else {
                throw MemoryContextError.invalidMemoryTitle
            }
            guard let content else {
                throw MemoryContextError.invalidMemoryContent
            }
            return try memoryAddReport(
                service: service,
                scope: resolvedScope,
                project: project,
                title: title,
                content: content
            )
        case "delete":
            return try memoryDeleteReport(
                service: service,
                scope: resolvedScope,
                project: project,
                entryID: entryID,
                title: title
            )
        default:
            throw ModelServiceError.httpFailure(0, "Unsupported memory action: \(action)")
        }
    }

    @MainActor
    func performWorkspaceBrowserAction(
        currentConversationID: UUID,
        action: String,
        projectID: String?,
        conversationID: String?,
        scope: String?,
        query: String?,
        sortBy: String?,
        ascending: Bool?,
        limit: Int?,
        turnCount: Int?
    ) throws -> String {
        let normalizedAction = action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let normalizedQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let normalizedSortBy = sortBy?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "updated"
        let resolvedAscending = ascending ?? false
        let resolvedLimit = max(limit ?? 10, 1)
        let resolvedTurnCount = max(turnCount ?? 8, 1)
        let currentConversation = try fetchConversationForProjectContext(id: currentConversationID)

        switch normalizedAction {
        case "list_projects":
            let projects = try fetchVisibleProjects()
                .filter { normalizedQuery.isEmpty || $0.title.localizedCaseInsensitiveContains(normalizedQuery) }
            let sorted = sortProjects(projects, by: normalizedSortBy, ascending: resolvedAscending)
            let lines = sorted.prefix(resolvedLimit).map { project in
                "- \(project.title) | id: \(project.id.uuidString) | updated: \(project.updatedAt.formatted(date: .abbreviated, time: .shortened)) | system memory: \(project.allowsSystemMemoryContext ? "shared" : "isolated")"
            }
            return """
            Projects:
            \(lines.isEmpty ? "No matching projects." : lines.joined(separator: "\n"))
            """
        case "list_conversations":
            let conversations = try conversationsForWorkspaceScope(
                currentConversation: currentConversation,
                scope: scope,
                projectID: projectID
            )
            let filtered = conversations.filter { conversation in
                normalizedQuery.isEmpty || conversation.title.localizedCaseInsensitiveContains(normalizedQuery)
            }
            let sorted = sortConversations(filtered, by: normalizedSortBy, ascending: resolvedAscending)
            let lines = sorted.prefix(resolvedLimit).map { conversation in
                let projectLabel = conversation.projectID.flatMap { id in
                    try? fetchProjectForProjectContext(id: id).title
                } ?? "Standalone"
                return "- \(conversation.title) | id: \(conversation.id.uuidString) | project: \(projectLabel) | updated: \(conversation.updatedAt.formatted(date: .abbreviated, time: .shortened))"
            }
            return """
            Conversations:
            \(lines.isEmpty ? "No matching conversations." : lines.joined(separator: "\n"))
            """
        case "view_project":
            guard let projectID, let resolvedProjectID = UUID(uuidString: projectID) else {
                throw ModelServiceError.httpFailure(0, "A valid projectID is required for view_project.")
            }
            let project = try fetchProjectForProjectContext(id: resolvedProjectID)
            let snapshot = try ProjectWorkspaceService().snapshot(for: project)
            let relatedConversations = try fetchProjectConversations(projectID: project.id)
            let fileLines = snapshot.fileEntries.prefix(resolvedLimit).map { entry in
                "- \((entry.isDirectory ? "[Folder]" : "[File]")) \(entry.relativePath)"
            }.joined(separator: "\n")
            let conversationLines = relatedConversations.prefix(resolvedLimit).map { conversation in
                "- \(conversation.title) | id: \(conversation.id.uuidString)"
            }.joined(separator: "\n")
            return """
            Project: \(project.title)
            ID: \(project.id.uuidString)
            Storage: \(project.storageDomain.displayName)
            System memory policy: \(project.allowsSystemMemoryContext ? "shared with system memory" : "isolated from system memory")
            Summary:
            \(snapshot.summaryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "No summary yet." : snapshot.summaryText)

            Files:
            \(fileLines.isEmpty ? "No files found." : fileLines)

            Conversations:
            \(conversationLines.isEmpty ? "No conversations found." : conversationLines)
            """
        case "view_conversation":
            guard let conversationID, let resolvedConversationID = UUID(uuidString: conversationID) else {
                throw ModelServiceError.httpFailure(0, "A valid conversationID is required for view_conversation.")
            }
            let conversation = try fetchConversationForProjectContext(id: resolvedConversationID)
            let projection = DefaultConversationProjectionService(modelContext: modelContext)
            let descriptor = FetchDescriptor<Branch>(
                predicate: #Predicate { $0.conversationID == resolvedConversationID }
            )
            let branches = try modelContext.fetch(descriptor)
            guard let primaryBranch = branches.first(where: { $0.isPrimary }) ?? branches.first(where: { $0.id == conversation.primaryBranchID }) ?? branches.first else {
                return """
                Conversation: \(conversation.title)
                ID: \(conversation.id.uuidString)
                No branch data is available for this conversation.
                """
            }
            let transcript = try projection.projectTranscript(
                conversationID: conversation.id,
                branchID: primaryBranch.id,
                headTurnID: nil
            )
            let recentTurns = transcript.suffix(resolvedTurnCount).map { turn in
                "\(turn.role.displayName): \(turn.displayText)"
            }.joined(separator: "\n")
            let projectLabel = conversation.projectID.flatMap { id in
                try? fetchProjectForProjectContext(id: id).title
            } ?? "Standalone"
            return """
            Conversation: \(conversation.title)
            ID: \(conversation.id.uuidString)
            Project: \(projectLabel)
            Updated: \(conversation.updatedAt.formatted(date: .abbreviated, time: .shortened))
            Recent turns:
            \(recentTurns.isEmpty ? "No turns yet." : recentTurns)
            """
        default:
            throw ModelServiceError.httpFailure(0, "Unsupported workspace browser action: \(action)")
        }
    }

    @MainActor
    func performWorkspaceFileLinkAction(
        conversationID: UUID,
        path: String?,
        title: String?
    ) throws -> String {
        let normalizedPath = path?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard normalizedPath.isEmpty == false else {
            return "{\"kind\":\"workspace_file_link\",\"files\":[]}"
        }

        let conversation = try fetchConversationForProjectContext(id: conversationID)
        let workspaceService = ProjectWorkspaceService()
        let resolvedURL: URL?

        if let projectID = conversation.projectID,
           let project = try? fetchProjectForProjectContext(id: projectID),
           normalizedPath.hasPrefix("/") == false {
            resolvedURL = workspaceService.fileURL(for: project, relativePath: normalizedPath)
        } else if normalizedPath.hasPrefix("/"),
                  let projectID = conversation.projectID,
                  let project = try? fetchProjectForProjectContext(id: projectID) {
            let candidateURL = URL(fileURLWithPath: normalizedPath)
            resolvedURL = workspaceService.relativePathIfContained(candidateURL, for: project) == nil ? nil : candidateURL
        } else {
            resolvedURL = nil
        }

        guard let resolvedURL,
              FileManager.default.fileExists(atPath: resolvedURL.path(percentEncoded: false)) else {
            return "{\"kind\":\"workspace_file_link\",\"files\":[]}"
        }

        let fileTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? title!.trimmingCharacters(in: .whitespacesAndNewlines)
            : resolvedURL.lastPathComponent
        let payload: [String: Any] = [
            "kind": "workspace_file_link",
            "files": [
                [
                    "title": fileTitle,
                    "path": resolvedURL.path(percentEncoded: false)
                ]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    @MainActor
    func fetchConversationForProjectContext(id: UUID) throws -> Conversation {
        let descriptor = FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == id })
        guard let conversation = try modelContext.fetch(descriptor).first else {
            throw ConversationDataError.conversationNotFound(id)
        }
        return conversation
    }

    @MainActor
    func fetchProjectForProjectContext(id: UUID) throws -> Project {
        let descriptor = FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })
        guard let project = try modelContext.fetch(descriptor).first else {
            throw ConversationDataError.projectNotFound(id)
        }
        return project
    }

    @MainActor
    func fetchProjectConversations(projectID: UUID) throws -> [Conversation] {
        let descriptor = FetchDescriptor<Conversation>(
            predicate: #Predicate { $0.projectID == projectID && $0.archived == false }
        )
        return try modelContext.fetch(descriptor).sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned {
                return lhs.pinned && !rhs.pinned
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    @MainActor
    func resolvedProjectForMemory(from conversation: Conversation) throws -> Project? {
        guard let projectID = conversation.projectID else {
            return nil
        }
        return try fetchProjectForProjectContext(id: projectID)
    }

    @MainActor
    private func resolveMemoryScope(requestedScope: String, project: Project?) throws -> MemoryScope {
        switch requestedScope {
        case "", "auto":
            return project == nil ? .system : .project
        case MemoryScope.system.rawValue:
            if let project, project.allowsSystemMemoryContext == false {
                throw MemoryContextError.systemMemoryNotAllowed
            }
            return .system
        case MemoryScope.project.rawValue:
            guard project != nil else {
                throw MemoryContextError.missingProjectMemory
            }
            return .project
        default:
            throw ModelServiceError.httpFailure(0, "Unsupported memory scope: \(requestedScope)")
        }
    }

    func summarizeProjectText(_ text: String, limit: Int) -> String {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { $0.isEmpty == false } ?? ""

        if normalized.count <= limit {
            return normalized
        }

        return String(normalized.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    func renderedMemoryContextBlock(
        title: String,
        entries: [MemoryEntry],
        emptyText: String,
        entryLimit: Int,
        contentCharacterLimit: Int
    ) -> ModelPromptContextBlock? {
        guard entries.isEmpty == false else {
            return ModelPromptContextBlock(title: title, content: emptyText)
        }

        let body = entries.prefix(entryLimit).map { entry in
            let normalizedContent = entry.content.trimmingCharacters(in: .whitespacesAndNewlines)
            let truncatedContent = normalizedContent.count > contentCharacterLimit
                ? String(normalizedContent.prefix(contentCharacterLimit)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
                : normalizedContent
            return """
            - [\(entry.id)] \(entry.title)
              \(truncatedContent)
            """
        }.joined(separator: "\n")

        let omittedCount = max(entries.count - entryLimit, 0)
        let footer = omittedCount > 0 ? "\n- \(omittedCount) more memory entries omitted." : ""

        return ModelPromptContextBlock(
            title: title,
            content: "\(body)\(footer)"
        )
    }

    func fittedContextBlocks(
        _ blocks: [ModelPromptContextBlock],
        maximumCharacters: Int
    ) -> [ModelPromptContextBlock] {
        guard maximumCharacters > 0 else {
            return []
        }

        var remaining = maximumCharacters
        var fitted = [ModelPromptContextBlock]()

        for block in blocks {
            let rendered = block.renderedMessage
            if rendered.count <= remaining {
                fitted.append(block)
                remaining -= rendered.count
                continue
            }

            let minimumContentLimit = max(remaining - block.title.count - 6, 0)
            guard minimumContentLimit > 24 else {
                break
            }

            let truncated = ModelPromptContextBlock(
                title: block.title,
                content: compactContextText(
                    block.content,
                    limit: minimumContentLimit,
                    appendOmissionHint: true
                )
            )
            guard truncated.renderedMessage.count <= remaining else {
                break
            }
            fitted.append(truncated)
            break
        }

        return fitted
    }

    private func compactContextText(
        _ text: String,
        limit: Int,
        appendOmissionHint: Bool = false
    ) -> String {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard normalized.count > limit else {
            return normalized
        }

        let omissionHint = appendOmissionHint
            ? "\n\nMore automatic context was omitted. Use tools for details."
            : "…"
        let safeLimit = max(limit - omissionHint.count, 0)
        let prefix = String(normalized.prefix(safeLimit)).trimmingCharacters(in: .whitespacesAndNewlines)
        return prefix + omissionHint
    }

    @MainActor
    private func fetchVisibleProjects() throws -> [Project] {
        try modelContext.fetch(
            FetchDescriptor<Project>(
                predicate: #Predicate { $0.archived == false }
            )
        )
    }

    @MainActor
    private func fetchVisibleConversations() throws -> [Conversation] {
        try modelContext.fetch(
            FetchDescriptor<Conversation>(
                predicate: #Predicate { $0.archived == false }
            )
        )
    }

    @MainActor
    private func conversationsForWorkspaceScope(
        currentConversation: Conversation,
        scope: String?,
        projectID: String?
    ) throws -> [Conversation] {
        let normalizedScope = scope?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? "all"
        let allConversations = try fetchVisibleConversations()
        switch normalizedScope {
        case "all":
            return allConversations
        case "current_project":
            guard let currentProjectID = currentConversation.projectID else {
                return []
            }
            return allConversations.filter { $0.projectID == currentProjectID }
        case "standalone":
            return allConversations.filter { $0.projectID == nil }
        case "project":
            guard let projectID, let resolvedProjectID = UUID(uuidString: projectID) else {
                throw ModelServiceError.httpFailure(0, "A valid projectID is required when scope is project.")
            }
            return allConversations.filter { $0.projectID == resolvedProjectID }
        default:
            throw ModelServiceError.httpFailure(0, "Unsupported conversation scope: \(normalizedScope)")
        }
    }

    private func sortProjects(_ projects: [Project], by sortBy: String, ascending: Bool) -> [Project] {
        projects.sorted { lhs, rhs in
            let comparison: ComparisonResult = switch sortBy {
            case "title":
                lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            case "created":
                lhs.createdAt == rhs.createdAt ? .orderedSame : (lhs.createdAt < rhs.createdAt ? .orderedAscending : .orderedDescending)
            default:
                lhs.updatedAt == rhs.updatedAt ? .orderedSame : (lhs.updatedAt < rhs.updatedAt ? .orderedAscending : .orderedDescending)
            }
            if comparison == .orderedSame {
                return lhs.id.uuidString < rhs.id.uuidString
            }
            return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
        }
    }

    private func sortConversations(_ conversations: [Conversation], by sortBy: String, ascending: Bool) -> [Conversation] {
        conversations.sorted { lhs, rhs in
            let comparison: ComparisonResult = switch sortBy {
            case "title":
                lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            case "created":
                lhs.createdAt == rhs.createdAt ? .orderedSame : (lhs.createdAt < rhs.createdAt ? .orderedAscending : .orderedDescending)
            default:
                lhs.updatedAt == rhs.updatedAt ? .orderedSame : (lhs.updatedAt < rhs.updatedAt ? .orderedAscending : .orderedDescending)
            }
            if comparison == .orderedSame {
                return lhs.id.uuidString < rhs.id.uuidString
            }
            return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
        }
    }

    @MainActor
    private func memoryListReport(
        service: MemoryContextService,
        scope: MemoryScope,
        project: Project?
    ) throws -> String {
        let entries: [MemoryEntry]
        switch scope {
        case .system:
            entries = try service.readSystemMemoryEntries()
        case .project:
            guard let project else {
                throw MemoryContextError.missingProjectMemory
            }
            entries = try service.readProjectMemoryEntries(for: project)
        }

        let lines = entries.isEmpty
            ? "No memory entries found."
            : entries.map { entry in
                "- [\(entry.id)] \(entry.title)"
            }.joined(separator: "\n")

        switch scope {
        case .system:
            return """
            Memory scope: System
            Entries: \(entries.count)

            \(lines)
            """
        case .project:
            guard let project else {
                throw MemoryContextError.missingProjectMemory
            }
            return """
            Memory scope: Project
            Project: \(project.title)
            Entries: \(entries.count)

            \(lines)
            """
        }
    }

    @MainActor
    private func memoryViewReport(
        service: MemoryContextService,
        scope: MemoryScope,
        project: Project?,
        entryID: String?,
        title: String?
    ) throws -> String {
        let entry = try service.findEntry(
            scope: scope,
            project: project,
            entryID: entryID,
            title: title
        )

        switch scope {
        case .system:
            return """
            Memory scope: System
            Entry: [\(entry.id)] \(entry.title)

            \(entry.content)
            """
        case .project:
            guard let project else {
                throw MemoryContextError.missingProjectMemory
            }
            return """
            Memory scope: Project
            Project: \(project.title)
            Entry: [\(entry.id)] \(entry.title)

            \(entry.content)
            """
        }
    }

    @MainActor
    private func memoryAddReport(
        service: MemoryContextService,
        scope: MemoryScope,
        project: Project?,
        title: String,
        content: String
    ) throws -> String {
        let updatedEntries = try service.addEntry(
            scope: scope,
            project: project,
            title: title,
            content: content
        )
        if let project {
            project.updatedAt = .now
            try modelContext.save()
        }
        let addedEntry = updatedEntries.last!

        switch scope {
        case .system:
            return """
            Memory scope: System
            Action: add
            Added entry: [\(addedEntry.id)] \(addedEntry.title)
            Total entries: \(updatedEntries.count)
            """
        case .project:
            guard let project else {
                throw MemoryContextError.missingProjectMemory
            }
            return """
            Memory scope: Project
            Project: \(project.title)
            Action: add
            Added entry: [\(addedEntry.id)] \(addedEntry.title)
            Total entries: \(updatedEntries.count)
            """
        }
    }

    @MainActor
    private func memoryDeleteReport(
        service: MemoryContextService,
        scope: MemoryScope,
        project: Project?,
        entryID: String?,
        title: String?
    ) throws -> String {
        let removedEntry = try service.findEntry(
            scope: scope,
            project: project,
            entryID: entryID,
            title: title
        )
        let remainingEntries = try service.deleteEntry(
            scope: scope,
            project: project,
            entryID: entryID,
            title: title
        )
        if let project {
            project.updatedAt = .now
            try modelContext.save()
        }

        switch scope {
        case .system:
            return """
            Memory scope: System
            Action: delete
            Deleted entry: [\(removedEntry.id)] \(removedEntry.title)
            Remaining entries: \(remainingEntries.count)
            """
        case .project:
            guard let project else {
                throw MemoryContextError.missingProjectMemory
            }
            return """
            Memory scope: Project
            Project: \(project.title)
            Action: delete
            Deleted entry: [\(removedEntry.id)] \(removedEntry.title)
            Remaining entries: \(remainingEntries.count)
            """
        }
    }
}
