import Foundation

enum ProjectFileToolError: LocalizedError {
    case missingProject
    case invalidPath
    case missingDirectory(String)
    case missingFile(String)
    case fileAlreadyExists(String)
    case notDirectory(String)
    case notFile(String)
    case unreadableTextFile(String)
    case missingSearchText(String)
    case invalidPatch
    case patchContextMismatch(Int)

    var errorDescription: String? {
        switch self {
        case .missingProject:
            return AppLocalization.string(
                "The current conversation is not attached to a project.",
                default: "The current conversation is not attached to a project."
            )
        case .invalidPath:
            return AppLocalization.string(
                "The requested path must be a project-relative path inside the current project folder.",
                default: "The requested path must be a project-relative path inside the current project folder."
            )
        case .missingDirectory(let path):
            return AppLocalization.format("Directory not found: %@", default: "Directory not found: %@", path)
        case .missingFile(let path):
            return AppLocalization.format("File not found: %@", default: "File not found: %@", path)
        case .fileAlreadyExists(let path):
            return AppLocalization.format("A file or folder already exists at %@.", default: "A file or folder already exists at %@.", path)
        case .notDirectory(let path):
            return AppLocalization.format("The path is not a directory: %@", default: "The path is not a directory: %@", path)
        case .notFile(let path):
            return AppLocalization.format("The path is not a regular file: %@", default: "The path is not a regular file: %@", path)
        case .unreadableTextFile(let path):
            return AppLocalization.format("The file is not a readable text file: %@", default: "The file is not a readable text file: %@", path)
        case .missingSearchText(let path):
            return AppLocalization.format("The target text was not found in %@.", default: "The target text was not found in %@.", path)
        case .invalidPatch:
            return AppLocalization.string(
                "The patch format is invalid. Provide unified diff hunks for a single file.",
                default: "The patch format is invalid. Provide unified diff hunks for a single file."
            )
        case .patchContextMismatch(let line):
            return AppLocalization.format(
                "The patch could not be applied because the file content does not match the patch near line %lld.",
                default: "The patch could not be applied because the file content does not match the patch near line %lld.",
                line
            )
        }
    }
}

private struct ProjectPatchHunk {
    struct Line {
        enum Kind {
            case context
            case add
            case remove
        }

        let kind: Kind
        let text: String
    }

    let oldStart: Int
    let lines: [Line]
}

extension LocalConversationEngine {
    @MainActor
    func performProjectFileToolAction(
        conversationID: UUID,
        request: ProjectFileToolRequest,
        toolConfiguration: AgentToolConfiguration
    ) throws -> String {
        let conversation = try fetchConversationForProjectContext(id: conversationID)
        guard let project = try resolvedProjectForMemory(from: conversation) else {
            throw ProjectFileToolError.missingProject
        }

        switch request.toolName {
        case .listDirectory:
            return try listDirectoryReport(
                for: project,
                path: request.path,
                limit: toolConfiguration.projectFileDirectoryDefaultResultLimit
            )
        case .findFiles:
            return try findFilesReport(
                for: project,
                pattern: request.pattern ?? "",
                path: request.path,
                limit: toolConfiguration.projectFileSearchDefaultResultLimit
            )
        case .findTextInFiles:
            return try findTextInFilesReport(
                for: project,
                query: request.pattern ?? "",
                path: request.path,
                limit: max(request.limit ?? toolConfiguration.projectFileSearchDefaultResultLimit, 1)
            )
        case .readFile:
            return try readProjectFileReport(
                for: project,
                path: request.path ?? "",
                offset: request.offset,
                limit: max(request.limit ?? toolConfiguration.projectFileReadDefaultLineLimit, 1),
                maxCharacters: toolConfiguration.projectFileReadMaxCharacterLimit
            )
        case .createFolder:
            return try createFolderReport(for: project, path: request.path ?? "")
        case .createFile:
            return try createFileReport(for: project, path: request.path ?? "", content: request.content ?? "")
        case .editFile:
            return try editFileReport(for: project, path: request.path ?? "", content: request.content ?? "")
        case .replaceString:
            return try replaceStringReport(
                for: project,
                path: request.path ?? "",
                oldString: request.oldString ?? "",
                newString: request.newString ?? "",
                replaceAll: request.replaceAll ?? false
            )
        case .applyPatch:
            return try applyPatchReport(for: project, path: request.path ?? "", patch: request.patch ?? "")
        default:
            throw ModelServiceError.httpFailure(
                0,
                AppLocalization.format(
                    "Unsupported project file tool: %@",
                    default: "Unsupported project file tool: %@",
                    request.toolName.rawValue
                )
            )
        }
    }

    @MainActor
    private func listDirectoryReport(
        for project: Project,
        path: String?,
        limit: Int
    ) throws -> String {
        let (directoryURL, relativePath) = try resolvedProjectPath(for: project, path: path, kind: .directory, allowRoot: true)
        let contents = try FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )
        let sorted = try contents.sorted { lhs, rhs in
            let lhsIsDirectory = try lhs.resourceValues(forKeys: [.isDirectoryKey]).isDirectory ?? false
            let rhsIsDirectory = try rhs.resourceValues(forKeys: [.isDirectoryKey]).isDirectory ?? false
            if lhsIsDirectory != rhsIsDirectory {
                return lhsIsDirectory && !rhsIsDirectory
            }
            return lhs.lastPathComponent.localizedCaseInsensitiveCompare(rhs.lastPathComponent) == .orderedAscending
        }

        let lines = try sorted.prefix(limit).map { entry -> String in
            let values = try entry.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            let isDirectory = values.isDirectory ?? false
            let entryRelativePath = relativePathForProjectURL(entry, project: project)
            if isDirectory {
                return AppLocalization.format("- [Folder] %@", default: "- [Folder] %@", entryRelativePath)
            }
            let size = values.fileSize.map {
                AppLocalization.format("%lld bytes", default: "%lld bytes", $0)
            } ?? AppLocalization.string("unknown size", default: "unknown size")
            return AppLocalization.format("- [File] %@ (%@)", default: "- [File] %@ (%@)", entryRelativePath, size)
        }
        let displayPath = relativePath.isEmpty
            ? AppLocalization.string(".", default: ".")
            : relativePath
        return """
        \(AppLocalization.format("Directory: %@", default: "Directory: %@", displayPath))
        \(AppLocalization.format("Entries shown: %lld", default: "Entries shown: %lld", lines.count))
        \(lines.isEmpty ? AppLocalization.string("No visible entries.", default: "No visible entries.") : lines.joined(separator: "\n"))
        """
    }

    @MainActor
    private func findFilesReport(
        for project: Project,
        pattern: String,
        path: String?,
        limit: Int
    ) throws -> String {
        let normalizedPattern = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedPattern.isEmpty == false else {
            throw ModelServiceError.httpFailure(0, AppLocalization.string("A file pattern is required.", default: "A file pattern is required."))
        }
        let (searchURL, _) = try resolvedProjectPath(for: project, path: path, kind: .fileOrDirectory, allowRoot: true)
        let regex = try regexForGlobPattern(normalizedPattern)
        let candidates = try enumeratedProjectFiles(for: project, startingAt: searchURL)
        let matches = candidates
            .map { relativePathForProjectURL($0, project: project) }
            .filter { relativePath in
                let relativeRange = NSRange(relativePath.startIndex..<relativePath.endIndex, in: relativePath)
                if regex.firstMatch(in: relativePath, range: relativeRange) != nil {
                    return true
                }
                if normalizedPattern.contains("/") == false {
                    let basename = URL(fileURLWithPath: relativePath).lastPathComponent
                    let basenameRange = NSRange(basename.startIndex..<basename.endIndex, in: basename)
                    return regex.firstMatch(in: basename, range: basenameRange) != nil
                }
                return false
            }
        let shown = Array(matches.prefix(limit))
        return """
        \(AppLocalization.format("Pattern: %@", default: "Pattern: %@", normalizedPattern))
        \(AppLocalization.format("Matches shown: %lld", default: "Matches shown: %lld", shown.count))
        \(shown.isEmpty ? AppLocalization.string("No matching files.", default: "No matching files.") : shown.map { AppLocalization.format("- %@", default: "- %@", $0) }.joined(separator: "\n"))
        """
    }

    @MainActor
    private func findTextInFilesReport(
        for project: Project,
        query: String,
        path: String?,
        limit: Int
    ) throws -> String {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedQuery.isEmpty == false else {
            throw ModelServiceError.httpFailure(0, AppLocalization.string("A text query is required.", default: "A text query is required."))
        }

        let (searchURL, _) = try resolvedProjectPath(for: project, path: path, kind: .fileOrDirectory, allowRoot: true)
        let files = try enumeratedProjectFiles(for: project, startingAt: searchURL)
        var matches: [String] = []

        for fileURL in files {
            guard matches.count < limit else { break }
            guard let content = try? readTextFile(at: fileURL) else { continue }
            let lines = content.components(separatedBy: .newlines)
            for (index, line) in lines.enumerated() where line.localizedCaseInsensitiveContains(normalizedQuery) {
                let relativePath = relativePathForProjectURL(fileURL, project: project)
                let excerpt = line.trimmingCharacters(in: .whitespacesAndNewlines)
                matches.append(
                    AppLocalization.format(
                        "- %@:%lld: %@",
                        default: "- %@:%lld: %@",
                        relativePath,
                        index + 1,
                        excerpt
                    )
                )
                if matches.count >= limit {
                    break
                }
            }
        }

        return """
        \(AppLocalization.format("Query: %@", default: "Query: %@", normalizedQuery))
        \(AppLocalization.format("Matches shown: %lld", default: "Matches shown: %lld", matches.count))
        \(matches.isEmpty ? AppLocalization.string("No matching text found.", default: "No matching text found.") : matches.joined(separator: "\n"))
        """
    }

    @MainActor
    private func readProjectFileReport(
        for project: Project,
        path: String,
        offset: Int?,
        limit: Int,
        maxCharacters: Int
    ) throws -> String {
        let (fileURL, relativePath) = try resolvedProjectPath(for: project, path: path, kind: .file, allowRoot: false)
        let content = try readTextFile(at: fileURL)
        let lines = content.components(separatedBy: .newlines)
        let startLine = max((offset ?? 1), 1)
        let boundedLimit = max(limit, 1)
        let startIndex = min(startLine - 1, lines.count)
        let endIndex = min(startIndex + boundedLimit, lines.count)
        let visibleLines = lines[startIndex..<endIndex]
            .enumerated()
            .map {
                AppLocalization.format(
                    "%lld: %@",
                    default: "%lld: %@",
                    startIndex + $0.offset + 1,
                    $0.element
                )
            }
            .joined(separator: "\n")
        let cappedBody: String
        if visibleLines.count > maxCharacters {
            cappedBody = String(visibleLines.prefix(maxCharacters)) + "\n" + AppLocalization.string("[truncated]", default: "[truncated]")
        } else {
            cappedBody = visibleLines
        }
        let endLine = visibleLines.isEmpty ? startLine : max(startLine, endIndex)
        return """
        \(AppLocalization.format("File: %@", default: "File: %@", relativePath))
        \(AppLocalization.format("Lines: %lld-%lld", default: "Lines: %lld-%lld", startLine, endLine))
        \(cappedBody.isEmpty ? AppLocalization.string("(empty file)", default: "(empty file)") : cappedBody)
        """
    }

    @MainActor
    private func createFolderReport(for project: Project, path: String) throws -> String {
        let (directoryURL, relativePath) = try resolvedProjectPath(for: project, path: path, kind: .createDirectory, allowRoot: false)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: directoryURL.path(percentEncoded: false), isDirectory: &isDirectory) {
            if isDirectory.boolValue {
                return AppLocalization.format("Folder already exists: %@", default: "Folder already exists: %@", relativePath)
            }
            throw ProjectFileToolError.fileAlreadyExists(relativePath)
        }
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        return AppLocalization.format("Created folder: %@", default: "Created folder: %@", relativePath)
    }

    @MainActor
    private func createFileReport(for project: Project, path: String, content: String) throws -> String {
        let (fileURL, relativePath) = try resolvedProjectPath(for: project, path: path, kind: .createFile, allowRoot: false)
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: fileURL.path(percentEncoded: false)) == false else {
            throw ProjectFileToolError.fileAlreadyExists(relativePath)
        }
        try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: fileURL, atomically: true, encoding: .utf8)
        return """
        \(AppLocalization.format("Created file: %@", default: "Created file: %@", relativePath))
        \(AppLocalization.format("Characters written: %lld", default: "Characters written: %lld", content.count))
        """
    }

    @MainActor
    private func editFileReport(for project: Project, path: String, content: String) throws -> String {
        let (fileURL, relativePath) = try resolvedProjectPath(for: project, path: path, kind: .file, allowRoot: false)
        _ = try readTextFile(at: fileURL)
        try content.write(to: fileURL, atomically: true, encoding: .utf8)
        return """
        \(AppLocalization.format("Updated file: %@", default: "Updated file: %@", relativePath))
        \(AppLocalization.format("Characters written: %lld", default: "Characters written: %lld", content.count))
        """
    }

    @MainActor
    private func replaceStringReport(
        for project: Project,
        path: String,
        oldString: String,
        newString: String,
        replaceAll: Bool
    ) throws -> String {
        guard oldString.isEmpty == false else {
            throw ModelServiceError.httpFailure(0, AppLocalization.string("oldString must not be empty.", default: "oldString must not be empty."))
        }
        let (fileURL, relativePath) = try resolvedProjectPath(for: project, path: path, kind: .file, allowRoot: false)
        let original = try readTextFile(at: fileURL)
        guard original.contains(oldString) else {
            throw ProjectFileToolError.missingSearchText(relativePath)
        }
        let updated: String
        let replacements: Int
        if replaceAll {
            replacements = original.components(separatedBy: oldString).count - 1
            updated = original.replacingOccurrences(of: oldString, with: newString)
        } else {
            replacements = 1
            updated = original.replacingOccurrences(of: oldString, with: newString, options: [], range: original.range(of: oldString))
        }
        try updated.write(to: fileURL, atomically: true, encoding: .utf8)
        return """
        \(AppLocalization.format("Updated file: %@", default: "Updated file: %@", relativePath))
        \(AppLocalization.format("Replacements: %lld", default: "Replacements: %lld", replacements))
        """
    }

    @MainActor
    private func applyPatchReport(for project: Project, path: String, patch: String) throws -> String {
        let (fileURL, relativePath) = try resolvedProjectPath(for: project, path: path, kind: .file, allowRoot: false)
        let original = try readTextFile(at: fileURL)
        let updated = try applyUnifiedPatch(patch, to: original)
        try updated.write(to: fileURL, atomically: true, encoding: .utf8)
        return """
        \(AppLocalization.format("Patched file: %@", default: "Patched file: %@", relativePath))
        \(AppLocalization.format("Characters written: %lld", default: "Characters written: %lld", updated.count))
        """
    }

    private enum ProjectPathKind {
        case directory
        case file
        case fileOrDirectory
        case createDirectory
        case createFile
    }

    @MainActor
    private func resolvedProjectPath(
        for project: Project,
        path: String?,
        kind: ProjectPathKind,
        allowRoot: Bool
    ) throws -> (URL, String) {
        let trimmed = (path ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            guard allowRoot else {
                throw ProjectFileToolError.invalidPath
            }
            let rootURL = ProjectWorkspaceService().descriptor(for: project).projectDirectoryURL
            return (rootURL, "")
        }
        guard trimmed.hasPrefix("/") == false else {
            throw ProjectFileToolError.invalidPath
        }

        let workspaceService = ProjectWorkspaceService()
        let descriptor = workspaceService.descriptor(for: project)
        let candidateURL = descriptor.projectDirectoryURL
            .appending(path: trimmed, directoryHint: .notDirectory)
            .standardizedFileURL
        guard workspaceService.relativePathIfContained(candidateURL, for: project) != nil else {
            throw ProjectFileToolError.invalidPath
        }

        let fileManager = FileManager.default
        let fileExists = fileManager.fileExists(atPath: candidateURL.path(percentEncoded: false))

        switch kind {
        case .directory:
            guard fileExists else { throw ProjectFileToolError.missingDirectory(trimmed) }
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: candidateURL.path(percentEncoded: false), isDirectory: &isDirectory), isDirectory.boolValue else {
                throw ProjectFileToolError.notDirectory(trimmed)
            }
        case .file:
            guard fileExists else { throw ProjectFileToolError.missingFile(trimmed) }
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: candidateURL.path(percentEncoded: false), isDirectory: &isDirectory), isDirectory.boolValue == false else {
                throw ProjectFileToolError.notFile(trimmed)
            }
        case .fileOrDirectory:
            guard fileExists else { throw ProjectFileToolError.missingFile(trimmed) }
        case .createDirectory:
            break
        case .createFile:
            break
        }

        return (candidateURL, trimmed)
    }

    @MainActor
    private func relativePathForProjectURL(_ url: URL, project: Project) -> String {
        ProjectWorkspaceService().relativePathIfContained(url, for: project) ?? url.lastPathComponent
    }

    @MainActor
    private func enumeratedProjectFiles(for project: Project, startingAt url: URL) throws -> [URL] {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory) else {
            return []
        }
        if isDirectory.boolValue == false {
            return [url]
        }
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return try enumerator.compactMap { item in
            guard let itemURL = item as? URL else { return nil }
            let values = try itemURL.resourceValues(forKeys: [.isDirectoryKey])
            return values.isDirectory == true ? nil : itemURL
        }
    }

    private func readTextFile(at url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        if data.contains(0) {
            throw ProjectFileToolError.unreadableTextFile(url.lastPathComponent)
        }
        if let value = String(data: data, encoding: .utf8) {
            return value
        }
        if let value = String(data: data, encoding: .utf16) {
            return value
        }
        if let value = String(data: data, encoding: .utf16LittleEndian) {
            return value
        }
        throw ProjectFileToolError.unreadableTextFile(url.lastPathComponent)
    }

    private func regexForGlobPattern(_ pattern: String) throws -> NSRegularExpression {
        var regex = "^"
        var index = pattern.startIndex

        while index < pattern.endIndex {
            let character = pattern[index]
            if character == "*" {
                let next = pattern.index(after: index)
                if next < pattern.endIndex, pattern[next] == "*" {
                    regex += ".*"
                    index = pattern.index(after: next)
                } else {
                    regex += #"[^/]*"#
                    index = next
                }
                continue
            }
            if character == "?" {
                regex += #"[^/]"#
                index = pattern.index(after: index)
                continue
            }
            let literal = NSRegularExpression.escapedPattern(for: String(character))
            regex += literal
            index = pattern.index(after: index)
        }

        regex += "$"
        return try NSRegularExpression(pattern: regex)
    }

    private func applyUnifiedPatch(_ patch: String, to original: String) throws -> String {
        let hunks = try parseUnifiedPatch(patch)
        let normalizedOriginal = original.replacingOccurrences(of: "\r\n", with: "\n")
        let hadTrailingNewline = normalizedOriginal.hasSuffix("\n")
        var originalLines = normalizedOriginal.components(separatedBy: "\n")
        if hadTrailingNewline, originalLines.isEmpty == false {
            originalLines.removeLast()
        }

        var output: [String] = []
        var currentIndex = 0

        for hunk in hunks {
            let targetIndex = max(hunk.oldStart - 1, 0)
            guard targetIndex <= originalLines.count else {
                throw ProjectFileToolError.invalidPatch
            }
            if targetIndex < currentIndex {
                throw ProjectFileToolError.invalidPatch
            }
            output.append(contentsOf: originalLines[currentIndex..<targetIndex])
            currentIndex = targetIndex

            for line in hunk.lines {
                switch line.kind {
                case .context:
                    guard currentIndex < originalLines.count, originalLines[currentIndex] == line.text else {
                        throw ProjectFileToolError.patchContextMismatch(currentIndex + 1)
                    }
                    output.append(line.text)
                    currentIndex += 1
                case .remove:
                    guard currentIndex < originalLines.count, originalLines[currentIndex] == line.text else {
                        throw ProjectFileToolError.patchContextMismatch(currentIndex + 1)
                    }
                    currentIndex += 1
                case .add:
                    output.append(line.text)
                }
            }
        }

        output.append(contentsOf: originalLines[currentIndex...])
        var result = output.joined(separator: "\n")
        if hadTrailingNewline {
            result.append("\n")
        }
        return result
    }

    private func parseUnifiedPatch(_ patch: String) throws -> [ProjectPatchHunk] {
        let lines = patch.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let headerExpression = try NSRegularExpression(pattern: #"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@"#)
        var index = 0
        var hunks: [ProjectPatchHunk] = []

        while index < lines.count {
            let line = lines[index]
            if line.hasPrefix("--- ") || line.hasPrefix("+++ ") || line.isEmpty {
                index += 1
                continue
            }

            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            guard let match = headerExpression.firstMatch(in: line, range: range) else {
                throw ProjectFileToolError.invalidPatch
            }
            guard let oldRange = Range(match.range(at: 1), in: line),
                  let oldStart = Int(line[oldRange]) else {
                throw ProjectFileToolError.invalidPatch
            }

            index += 1
            var hunkLines: [ProjectPatchHunk.Line] = []
            while index < lines.count {
                let candidate = lines[index]
                if candidate.isEmpty, index == lines.count - 1 {
                    index += 1
                    break
                }
                if candidate.hasPrefix("@@ ") || candidate.hasPrefix("@@") {
                    break
                }
                if candidate == #"\ No newline at end of file"# {
                    index += 1
                    continue
                }
                guard let marker = candidate.first else {
                    hunkLines.append(.init(kind: .context, text: ""))
                    index += 1
                    continue
                }
                let text = String(candidate.dropFirst())
                switch marker {
                case " ":
                    hunkLines.append(.init(kind: .context, text: text))
                case "+":
                    hunkLines.append(.init(kind: .add, text: text))
                case "-":
                    hunkLines.append(.init(kind: .remove, text: text))
                default:
                    throw ProjectFileToolError.invalidPatch
                }
                index += 1
            }

            hunks.append(ProjectPatchHunk(oldStart: oldStart, lines: hunkLines))
        }

        guard hunks.isEmpty == false else {
            throw ProjectFileToolError.invalidPatch
        }
        return hunks
    }
}
