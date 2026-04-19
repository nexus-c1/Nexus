import Foundation

enum MemoryScope: String, Sendable, CaseIterable {
    case system
    case project

    var displayName: String {
        switch self {
        case .system:
            AppLocalization.string("System", default: "System")
        case .project:
            AppLocalization.string("Project", default: "Project")
        }
    }
}

struct MemoryEntry: Identifiable, Sendable, Equatable {
    let id: String
    let title: String
    let content: String
}

struct MemoryContextSnapshot: Sendable {
    let systemEntries: [MemoryEntry]
    let projectEntries: [MemoryEntry]
}

enum MemoryContextError: LocalizedError {
    case missingProjectMemory
    case systemMemoryNotAllowed
    case invalidMemoryTitle
    case invalidMemoryContent
    case memoryEntryNotFound
    case unavailableRootDirectory

    var errorDescription: String? {
        switch self {
        case .missingProjectMemory:
            AppLocalization.string("Project memory is unavailable because this conversation is not attached to a project.", default: "Project memory is unavailable because this conversation is not attached to a project.")
        case .systemMemoryNotAllowed:
            AppLocalization.string("System memory is disabled for this project.", default: "System memory is disabled for this project.")
        case .invalidMemoryTitle:
            AppLocalization.string("Memory title cannot be empty.", default: "Memory title cannot be empty.")
        case .invalidMemoryContent:
            AppLocalization.string("Memory content cannot be empty.", default: "Memory content cannot be empty.")
        case .memoryEntryNotFound:
            AppLocalization.string("The requested memory entry could not be found.", default: "The requested memory entry could not be found.")
        case .unavailableRootDirectory:
            AppLocalization.string("The memory storage directory is unavailable.", default: "The memory storage directory is unavailable.")
        }
    }
}

struct MemoryContextService {
    private let fileManager = FileManager.default
    private let workspaceService = ProjectWorkspaceService()

    func readSystemMemoryEntries() throws -> [MemoryEntry] {
        let url = try systemMemoryFileURL()
        try ensureSystemMemoryFileExists(at: url)
        return try parseEntries(from: String(contentsOf: url, encoding: .utf8))
    }

    func readProjectMemoryEntries(for project: Project) throws -> [MemoryEntry] {
        let url = workspaceService.descriptor(for: project).memoryFileURL
        try ensureProjectMemoryFileExists(at: url, projectTitle: project.title)
        return try parseEntries(from: String(contentsOf: url, encoding: .utf8))
    }

    func readSystemMemoryMarkdown() throws -> String {
        let entries = try readSystemMemoryEntries()
        return renderMarkdown(
            heading: "System Memory",
            description: "Durable facts, preferences, and constraints shared across conversations.",
            entries: entries
        )
    }

    func readProjectMemoryMarkdown(for project: Project) throws -> String {
        let entries = try readProjectMemoryEntries(for: project)
        return renderMarkdown(
            heading: "\(project.title) Memory",
            description: "Durable facts, preferences, decisions, and constraints specific to this project.",
            entries: entries
        )
    }

    func snapshot(for project: Project?) throws -> MemoryContextSnapshot {
        if let project {
            return MemoryContextSnapshot(
                systemEntries: project.allowsSystemMemoryContext ? try readSystemMemoryEntries() : [],
                projectEntries: try readProjectMemoryEntries(for: project)
            )
        }

        return MemoryContextSnapshot(
            systemEntries: try readSystemMemoryEntries(),
            projectEntries: []
        )
    }

    func addEntry(
        scope: MemoryScope,
        project: Project?,
        title: String,
        content: String
    ) throws -> [MemoryEntry] {
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedTitle.isEmpty == false else {
            throw MemoryContextError.invalidMemoryTitle
        }
        guard normalizedContent.isEmpty == false else {
            throw MemoryContextError.invalidMemoryContent
        }

        var entries = try entries(for: scope, project: project)
        entries.append(
            MemoryEntry(
                id: memoryEntryIdentifier(),
                title: normalizedTitle,
                content: normalizedContent
            )
        )
        try write(entries: entries, scope: scope, project: project)
        return entries
    }

    func deleteEntry(
        scope: MemoryScope,
        project: Project?,
        entryID: String?,
        title: String?
    ) throws -> [MemoryEntry] {
        let normalizedEntryID = entryID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let normalizedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var entries = try entries(for: scope, project: project)
        let originalCount = entries.count
        entries.removeAll { entry in
            if normalizedEntryID.isEmpty == false {
                return entry.id == normalizedEntryID
            }
            if normalizedTitle.isEmpty == false {
                return entry.title.localizedCaseInsensitiveCompare(normalizedTitle) == .orderedSame
            }
            return false
        }
        guard entries.count != originalCount else {
            throw MemoryContextError.memoryEntryNotFound
        }
        try write(entries: entries, scope: scope, project: project)
        return entries
    }

    func findEntry(
        scope: MemoryScope,
        project: Project?,
        entryID: String?,
        title: String?
    ) throws -> MemoryEntry {
        let normalizedEntryID = entryID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let normalizedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let entries = try entries(for: scope, project: project)
        if let entry = entries.first(where: { normalizedEntryID.isEmpty == false && $0.id == normalizedEntryID }) {
            return entry
        }
        if let entry = entries.first(where: { normalizedTitle.isEmpty == false && $0.title.localizedCaseInsensitiveCompare(normalizedTitle) == .orderedSame }) {
            return entry
        }
        throw MemoryContextError.memoryEntryNotFound
    }

    func systemMemoryFileURL() throws -> URL {
        let root = try rootDirectory()
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appending(path: "system-memory.md", directoryHint: .notDirectory)
    }

    private func entries(for scope: MemoryScope, project: Project?) throws -> [MemoryEntry] {
        switch scope {
        case .system:
            return try readSystemMemoryEntries()
        case .project:
            guard let project else {
                throw MemoryContextError.missingProjectMemory
            }
            return try readProjectMemoryEntries(for: project)
        }
    }

    private func write(entries: [MemoryEntry], scope: MemoryScope, project: Project?) throws {
        switch scope {
        case .system:
            let url = try systemMemoryFileURL()
            try renderMarkdown(
                heading: "System Memory",
                description: "Durable facts, preferences, and constraints shared across conversations.",
                entries: entries
            ).write(to: url, atomically: true, encoding: .utf8)
        case .project:
            guard let project else {
                throw MemoryContextError.missingProjectMemory
            }
            let url = workspaceService.descriptor(for: project).memoryFileURL
            try renderMarkdown(
                heading: "\(project.title) Memory",
                description: "Durable facts, preferences, decisions, and constraints specific to this project.",
                entries: entries
            ).write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func rootDirectory() throws -> URL {
        if let ubiquityDirectory = fileManager.url(forUbiquityContainerIdentifier: nil)?
            .appending(path: "Documents", directoryHint: .isDirectory)
            .appending(path: "Memory", directoryHint: .isDirectory) {
            return ubiquityDirectory
        }

        guard let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw MemoryContextError.unavailableRootDirectory
        }

        return applicationSupport
            .appending(path: Bundle.main.bundleIdentifier ?? "Nexus", directoryHint: .isDirectory)
            .appending(path: "Memory", directoryHint: .isDirectory)
    }

    private func ensureSystemMemoryFileExists(at url: URL) throws {
        if fileManager.fileExists(atPath: url.path(percentEncoded: false)) == false {
            try renderMarkdown(
                heading: "System Memory",
                description: "Durable facts, preferences, and constraints shared across conversations.",
                entries: []
            ).write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func ensureProjectMemoryFileExists(at url: URL, projectTitle: String) throws {
        if fileManager.fileExists(atPath: url.path(percentEncoded: false)) == false {
            try renderMarkdown(
                heading: "\(projectTitle) Memory",
                description: "Durable facts, preferences, decisions, and constraints specific to this project.",
                entries: []
            ).write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func renderMarkdown(
        heading: String,
        description: String,
        entries: [MemoryEntry]
    ) -> String {
        let entryText = entries.isEmpty
            ? "_No entries yet._"
            : entries.map { entry in
                """
                ## [\(entry.id)] \(entry.title)

                \(entry.content)
                """
            }.joined(separator: "\n\n")

        return """
        # \(heading)

        \(description)

        \(entryText)
        """
    }

    private func parseEntries(from markdown: String) throws -> [MemoryEntry] {
        let pattern = #"(?ms)^## \[([^\]]+)\] (.+?)\n\n(.*?)(?=^## \[|\z)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return []
        }
        let range = NSRange(markdown.startIndex..<markdown.endIndex, in: markdown)
        return regex.matches(in: markdown, options: [], range: range).compactMap { match in
            guard
                let idRange = Range(match.range(at: 1), in: markdown),
                let titleRange = Range(match.range(at: 2), in: markdown),
                let contentRange = Range(match.range(at: 3), in: markdown)
            else {
                return nil
            }
            return MemoryEntry(
                id: String(markdown[idRange]).trimmingCharacters(in: .whitespacesAndNewlines),
                title: String(markdown[titleRange]).trimmingCharacters(in: .whitespacesAndNewlines),
                content: String(markdown[contentRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
    }

    private func memoryEntryIdentifier() -> String {
        String(UUID().uuidString.prefix(8)).lowercased()
    }
}
