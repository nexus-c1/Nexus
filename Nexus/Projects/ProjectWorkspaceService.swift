import Foundation
import UniformTypeIdentifiers

struct ProjectWorkspaceFileEntry: Identifiable, Sendable {
    let id: String
    let relativePath: String
    let isDirectory: Bool
}

struct ProjectWorkspaceDescriptor: Sendable {
    let storageDomain: ProjectStorageDomain
    let rootDirectoryURL: URL
    let projectDirectoryURL: URL
    let inboxDirectoryURL: URL
    let sourcesDirectoryURL: URL
    let outputsDirectoryURL: URL
    let exportsDirectoryURL: URL
    let scratchDirectoryURL: URL
    let logsDirectoryURL: URL
    let summaryFileURL: URL
    let memoryFileURL: URL
    let folderName: String
    let slug: String
}

struct ProjectWorkspaceSnapshot: Sendable {
    let descriptor: ProjectWorkspaceDescriptor
    let summaryText: String
    let fileEntries: [ProjectWorkspaceFileEntry]
}

struct ProjectWorkspaceImportedFile: Sendable {
    let url: URL
    let relativePath: String
    let fileSizeBytes: Int64?
    let contentType: String?
}

enum ProjectWorkspaceError: LocalizedError {
    case invalidProjectTitle
    case missingApplicationSupportDirectory
    case invalidWorkspacePath
    case directoryImportUnsupported
    case invalidScopedFileAccess

    var errorDescription: String? {
        switch self {
        case .invalidProjectTitle:
            AppLocalization.string("Enter a project name before creating the workspace.", default: "Enter a project name before creating the workspace.")
        case .missingApplicationSupportDirectory:
            AppLocalization.string("The app workspace directory is unavailable.", default: "The app workspace directory is unavailable.")
        case .invalidWorkspacePath:
            AppLocalization.string("The project workspace path is invalid.", default: "The project workspace path is invalid.")
        case .directoryImportUnsupported:
            AppLocalization.string("Folders cannot be imported into a managed project yet.", default: "Folders cannot be imported into a managed project yet.")
        case .invalidScopedFileAccess:
            AppLocalization.string("The selected file could not be accessed.", default: "The selected file could not be accessed.")
        }
    }
}

struct ProjectWorkspaceService {
    private let fileManager = FileManager.default

    func createWorkspace(forProjectTitle title: String) throws -> ProjectWorkspaceDescriptor {
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedTitle.isEmpty == false else {
            throw ProjectWorkspaceError.invalidProjectTitle
        }

        let baseSlug = slug(for: normalizedTitle)
        let root = try rootDirectory()
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)

        let folderName = try uniqueFolderName(baseSlug: baseSlug, in: root)
        let projectDirectoryURL = root.appending(path: folderName, directoryHint: .isDirectory)
        try fileManager.createDirectory(at: projectDirectoryURL, withIntermediateDirectories: true)

        let inboxDirectoryURL = projectDirectoryURL.appending(path: "Inbox", directoryHint: .isDirectory)
        let sourcesDirectoryURL = projectDirectoryURL.appending(path: "Sources", directoryHint: .isDirectory)
        let outputsDirectoryURL = projectDirectoryURL.appending(path: "Outputs", directoryHint: .isDirectory)
        let exportsDirectoryURL = projectDirectoryURL.appending(path: "Exports", directoryHint: .isDirectory)
        let scratchDirectoryURL = projectDirectoryURL.appending(path: "Scratch", directoryHint: .isDirectory)
        let logsDirectoryURL = projectDirectoryURL.appending(path: "Logs", directoryHint: .isDirectory)
        let summaryFileURL = projectDirectoryURL.appending(path: "summary.md", directoryHint: .notDirectory)
        let memoryFileURL = projectDirectoryURL.appending(path: "memory.md", directoryHint: .notDirectory)

        let directories = [
            inboxDirectoryURL,
            sourcesDirectoryURL,
            outputsDirectoryURL,
            exportsDirectoryURL,
            scratchDirectoryURL,
            logsDirectoryURL,
        ]

        for directory in directories {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        if fileManager.fileExists(atPath: summaryFileURL.path(percentEncoded: false)) == false {
            let summary = initialSummaryMarkdown(projectTitle: normalizedTitle)
            try summary.write(to: summaryFileURL, atomically: true, encoding: .utf8)
        }
        if fileManager.fileExists(atPath: memoryFileURL.path(percentEncoded: false)) == false {
            let memory = initialMemoryMarkdown(projectTitle: normalizedTitle)
            try memory.write(to: memoryFileURL, atomically: true, encoding: .utf8)
        }

        return makeDescriptor(
            storageDomain: resolvedStorageDomain(),
            rootDirectoryURL: root,
            projectDirectoryURL: projectDirectoryURL,
            folderName: folderName,
            slug: folderName
        )
    }

    func descriptor(for project: Project) -> ProjectWorkspaceDescriptor {
        guard project.workspaceRootPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return makeFallbackDescriptor(for: project)
        }

        let projectDirectoryURL = URL(filePath: project.workspaceRootPath, directoryHint: .isDirectory)
        return makeDescriptor(
            storageDomain: project.storageDomain,
            rootDirectoryURL: projectDirectoryURL.deletingLastPathComponent(),
            projectDirectoryURL: projectDirectoryURL,
            folderName: project.workspaceFolderName,
            slug: project.slug
        )
    }

    func readSummary(for project: Project) throws -> String {
        let descriptor = descriptor(for: project)
        guard fileManager.fileExists(atPath: descriptor.summaryFileURL.path(percentEncoded: false)) else {
            return ""
        }

        return try String(contentsOf: descriptor.summaryFileURL, encoding: .utf8)
    }

    func fileEntries(for project: Project) throws -> [ProjectWorkspaceFileEntry] {
        let descriptor = descriptor(for: project)
        guard fileManager.fileExists(atPath: descriptor.projectDirectoryURL.path(percentEncoded: false)) else {
            return []
        }

        guard let enumerator = fileManager.enumerator(
            at: descriptor.projectDirectoryURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var entries: [ProjectWorkspaceFileEntry] = []

        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: [.isDirectoryKey])
            let relativePath = relativePath(for: url, root: descriptor.projectDirectoryURL)
            guard relativePath.isEmpty == false else {
                continue
            }
            if relativePath == descriptor.summaryFileURL.lastPathComponent {
                continue
            }
            if relativePath == descriptor.memoryFileURL.lastPathComponent {
                continue
            }

            entries.append(
                ProjectWorkspaceFileEntry(
                    id: relativePath,
                    relativePath: relativePath,
                    isDirectory: values.isDirectory ?? false
                )
            )
        }

        return entries.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            return lhs.relativePath.localizedCaseInsensitiveCompare(rhs.relativePath) == .orderedAscending
        }
    }

    func snapshot(for project: Project) throws -> ProjectWorkspaceSnapshot {
        let descriptor = descriptor(for: project)
        return ProjectWorkspaceSnapshot(
            descriptor: descriptor,
            summaryText: try readSummary(for: project),
            fileEntries: try fileEntries(for: project)
        )
    }

    func fileURL(for project: Project, relativePath: String) -> URL? {
        try? resolvedContainedURL(for: project, relativePath: relativePath)
    }

    func relativePathIfContained(_ url: URL, for project: Project) -> String? {
        let descriptor = descriptor(for: project)
        let projectURL = descriptor.projectDirectoryURL.standardizedFileURL
        let candidate = url.standardizedFileURL
        let projectComponents = projectURL.pathComponents
        let candidateComponents = candidate.pathComponents
        guard candidateComponents.starts(with: projectComponents) else {
            return nil
        }
        let relative = relativePath(for: candidate, root: projectURL)
        return relative.isEmpty ? nil : relative
    }

    func importFiles(_ sourceURLs: [URL], into project: Project) throws -> [ProjectWorkspaceImportedFile] {
        let descriptor = descriptor(for: project)
        try fileManager.createDirectory(at: descriptor.inboxDirectoryURL, withIntermediateDirectories: true)

        return try sourceURLs.map { sourceURL in
            try withSecurityScopedAccess(to: sourceURL) {
                let values = try sourceURL.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey, .isDirectoryKey])
                if values.isDirectory == true {
                    throw ProjectWorkspaceError.directoryImportUnsupported
                }

                let destinationURL = uniqueImportURL(
                    for: sourceURL.lastPathComponent,
                    in: descriptor.inboxDirectoryURL
                )
                if fileManager.fileExists(atPath: destinationURL.path(percentEncoded: false)) {
                    try fileManager.removeItem(at: destinationURL)
                }
                try fileManager.copyItem(at: sourceURL, to: destinationURL)
                return ProjectWorkspaceImportedFile(
                    url: destinationURL,
                    relativePath: relativePath(for: destinationURL, root: descriptor.projectDirectoryURL),
                    fileSizeBytes: values.fileSize.map(Int64.init),
                    contentType: values.contentType?.identifier
                )
            }
        }
    }

    func fileExists(for project: Project, relativePath: String) -> Bool {
        guard let url = try? resolvedContainedURL(for: project, relativePath: relativePath) else {
            return false
        }
        return fileManager.fileExists(atPath: url.path(percentEncoded: false))
    }

    private func rootDirectory() throws -> URL {
        if let ubiquityDirectory = fileManager.url(forUbiquityContainerIdentifier: nil)?
            .appending(path: "Documents", directoryHint: .isDirectory)
            .appending(path: "Projects", directoryHint: .isDirectory) {
            return ubiquityDirectory
        }

        guard let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw ProjectWorkspaceError.missingApplicationSupportDirectory
        }

        return applicationSupport
            .appending(path: Bundle.main.bundleIdentifier ?? "Nexus", directoryHint: .isDirectory)
            .appending(path: "Projects", directoryHint: .isDirectory)
    }

    private func relativePath(for url: URL, root: URL) -> String {
        let rootComponents = root.standardizedFileURL.pathComponents
        let urlComponents = url.standardizedFileURL.pathComponents
        guard urlComponents.count >= rootComponents.count else {
            return url.lastPathComponent
        }
        return urlComponents.dropFirst(rootComponents.count).joined(separator: "/")
    }

    private func makeDescriptor(
        storageDomain: ProjectStorageDomain,
        rootDirectoryURL: URL,
        projectDirectoryURL: URL,
        folderName: String,
        slug: String
    ) -> ProjectWorkspaceDescriptor {
        ProjectWorkspaceDescriptor(
            storageDomain: storageDomain,
            rootDirectoryURL: rootDirectoryURL,
            projectDirectoryURL: projectDirectoryURL,
            inboxDirectoryURL: projectDirectoryURL.appending(path: "Inbox", directoryHint: .isDirectory),
            sourcesDirectoryURL: projectDirectoryURL.appending(path: "Sources", directoryHint: .isDirectory),
            outputsDirectoryURL: projectDirectoryURL.appending(path: "Outputs", directoryHint: .isDirectory),
            exportsDirectoryURL: projectDirectoryURL.appending(path: "Exports", directoryHint: .isDirectory),
            scratchDirectoryURL: projectDirectoryURL.appending(path: "Scratch", directoryHint: .isDirectory),
            logsDirectoryURL: projectDirectoryURL.appending(path: "Logs", directoryHint: .isDirectory),
            summaryFileURL: projectDirectoryURL.appending(path: "summary.md", directoryHint: .notDirectory),
            memoryFileURL: projectDirectoryURL.appending(path: "memory.md", directoryHint: .notDirectory),
            folderName: folderName,
            slug: slug
        )
    }

    private func makeFallbackDescriptor(for project: Project) -> ProjectWorkspaceDescriptor {
        let rootDirectoryURL: URL
        if let directory = try? rootDirectory() {
            rootDirectoryURL = directory
        } else {
            rootDirectoryURL = URL(filePath: NSTemporaryDirectory(), directoryHint: .isDirectory)
        }
        let folderName = project.workspaceFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (project.slug.isEmpty ? "project" : project.slug)
            : project.workspaceFolderName
        let projectDirectoryURL = rootDirectoryURL.appending(path: folderName, directoryHint: .isDirectory)
        return makeDescriptor(
            storageDomain: project.storageDomain,
            rootDirectoryURL: rootDirectoryURL,
            projectDirectoryURL: projectDirectoryURL,
            folderName: folderName,
            slug: project.slug.isEmpty ? folderName : project.slug
        )
    }

    private func resolvedStorageDomain() -> ProjectStorageDomain {
        fileManager.url(forUbiquityContainerIdentifier: nil) == nil ? .localWorkspace : .managedICloud
    }

    private func uniqueImportURL(for fileName: String, in directoryURL: URL) -> URL {
        let sourceURL = URL(filePath: fileName)
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let pathExtension = sourceURL.pathExtension
        var candidate = directoryURL.appending(path: fileName, directoryHint: .notDirectory)
        var index = 2

        while fileManager.fileExists(atPath: candidate.path(percentEncoded: false)) {
            let nextName = pathExtension.isEmpty
                ? "\(baseName)-\(index)"
                : "\(baseName)-\(index).\(pathExtension)"
            candidate = directoryURL.appending(path: nextName, directoryHint: .notDirectory)
            index += 1
        }

        return candidate
    }

    private func uniqueFolderName(baseSlug: String, in rootDirectoryURL: URL) throws -> String {
        var candidate = baseSlug
        var index = 2

        while fileManager.fileExists(atPath: rootDirectoryURL.appending(path: candidate, directoryHint: .isDirectory).path(percentEncoded: false)) {
            candidate = "\(baseSlug)-\(index)"
            index += 1
        }

        return candidate
    }

    private func slug(for title: String) -> String {
        let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let dashed = folded
            .replacingOccurrences(of: #"[^a-zA-Z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            .lowercased()

        return dashed.isEmpty ? "project" : dashed
    }

    private func resolvedContainedURL(for project: Project, relativePath: String) throws -> URL {
        let normalizedPath = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedPath.isEmpty == false, normalizedPath.hasPrefix("/") == false else {
            throw ProjectWorkspaceError.invalidWorkspacePath
        }

        let descriptor = descriptor(for: project)
        let candidate = descriptor.projectDirectoryURL
            .appending(path: normalizedPath, directoryHint: .notDirectory)
            .standardizedFileURL
        guard relativePathIfContained(candidate, for: project) != nil else {
            throw ProjectWorkspaceError.invalidWorkspacePath
        }
        return candidate
    }

    private func withSecurityScopedAccess<T>(to url: URL, perform action: () throws -> T) throws -> T {
        let didStartAccessing = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            return try action()
        } catch let error as CocoaError where error.code == .fileReadNoPermission {
            throw ProjectWorkspaceError.invalidScopedFileAccess
        } catch {
            throw error
        }
    }

    private func initialSummaryMarkdown(projectTitle: String) -> String {
        """
        # \(projectTitle)

        This file summarizes the managed project workspace.

        ## Folders

        - `Inbox/`
        - `Sources/`
        - `Outputs/`
        - `Exports/`
        - `Scratch/`
        - `Logs/`
        """
    }

    private func initialMemoryMarkdown(projectTitle: String) -> String {
        """
        # \(projectTitle) Memory

        Use this file for durable project-specific facts, preferences, decisions, and constraints.
        """
    }
}
