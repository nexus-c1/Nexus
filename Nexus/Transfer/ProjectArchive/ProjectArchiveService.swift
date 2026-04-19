import Foundation
import Combine
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ProjectArchivePayload: Codable {
    let formatVersion: Int
    let exportedAt: Date
    let project: ProjectRecord
    let files: [FileRecord]
    let conversations: [ChatArchivePayload]

    struct ProjectRecord: Codable {
        let title: String
        let createdAt: Date
        let updatedAt: Date
        let allowsSystemMemoryContext: Bool
        let summaryText: String
        let memoryText: String
    }

    struct FileRecord: Codable, Sendable {
        let relativePath: String
        let sizeBytes: Int64
    }
}

private actor ProjectArchiveFileIO {
    func readArchiveEntries(from url: URL, sizeLimitBytes: Int64) throws -> [SimpleZipArchive.Entry] {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let archiveSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        if archiveSize > sizeLimitBytes {
            throw ProjectArchiveError.archiveTooLarge(archiveSize)
        }

        let archiveData = try Data(contentsOf: url)
        return try SimpleZipArchive.readArchive(data: archiveData)
    }

    func makeArchive(entries: [SimpleZipArchive.Entry]) throws -> Data {
        try SimpleZipArchive.makeArchive(entries: entries)
    }

    func readFile(at url: URL) throws -> Data {
        try Data(contentsOf: url)
    }

    func writeFile(data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    func writeText(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    func removeItem(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
}

enum ProjectArchiveCoders {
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

enum ProjectArchiveError: LocalizedError {
    case projectNotFound(UUID)
    case invalidArchive
    case missingProjectPayload
    case missingProjectFile(String)
    case unsupportedArchiveVersion(Int)
    case invalidProjectPath(String)
    case duplicateArchiveEntry(String)
    case reservedProjectPath(String)
    case archiveTooLarge(Int64)
    case cleanupFailed(String)

    var errorDescription: String? {
        switch self {
        case .projectNotFound(let id):
            return "Project not found for export: \(id.uuidString)"
        case .invalidArchive:
            return "The selected archive isn't a valid Nexus project package."
        case .missingProjectPayload:
            return "The archive doesn't contain a project payload."
        case .missingProjectFile(let path):
            return "The archive is missing a project file: \(path)."
        case .unsupportedArchiveVersion(let version):
            return "Unsupported Nexus project archive format version: \(version)."
        case .invalidProjectPath(let path):
            return "The archive contains an invalid project path: \(path)."
        case .duplicateArchiveEntry(let path):
            return "The archive contains duplicate entries for \(path)."
        case .reservedProjectPath(let path):
            return "The archive uses a reserved project path: \(path)."
        case .archiveTooLarge(let size):
            return "The project archive is too large to import safely (\(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)))."
        case .cleanupFailed(let details):
            return "Project import failed and cleanup was incomplete: \(details)"
        }
    }
}

@MainActor
struct ProjectArchiveService {
    let modelContext: ModelContext
    private let fileIO = ProjectArchiveFileIO()

    func makeExportDocument(projectID: UUID) async throws -> (document: ProjectArchiveDocument, filename: String) {
        let payload = try payload(for: projectID)
        let archiveData = try await makeArchiveData(projectID: projectID, payload: payload)
        return (
            document: ProjectArchiveDocument(data: archiveData),
            filename: sanitizedArchiveName(payload.project.title)
        )
    }

    func previewImport(from url: URL) async throws -> ProjectArchiveImportPreview {
        let payload = try await payload(from: url)
        return ProjectArchiveImportPreview(
            title: payload.project.title,
            exportedAt: payload.exportedAt,
            updatedAt: payload.project.updatedAt,
            fileCount: payload.files.count,
            totalBytes: payload.files.reduce(into: 0) { $0 += $1.sizeBytes },
            allowsSystemMemoryContext: payload.project.allowsSystemMemoryContext
        )
    }

    @discardableResult
    func importProject(from url: URL) async throws -> Project {
        let payload = try await payload(from: url)
        let archiveEntries = try await archiveEntries(from: url)
        let store = SwiftDataConversationStore(modelContext: modelContext, deviceID: AppDevice.currentID)
        let project = try store.createProject(title: payload.project.title)
        let workspaceService = ProjectWorkspaceService()
        let descriptor = workspaceService.descriptor(for: project)
        let chatArchiveService = ChatArchiveService(modelContext: modelContext)

        do {
            try await fileIO.writeText(payload.project.summaryText, to: descriptor.summaryFileURL)
            try await fileIO.writeText(payload.project.memoryText, to: descriptor.memoryFileURL)

            for file in payload.files {
                guard let data = archiveEntries["workspace/\(file.relativePath)"] else {
                    throw ProjectArchiveError.missingProjectFile(file.relativePath)
                }
                let destinationURL = try destinationURL(for: file.relativePath, in: descriptor.projectDirectoryURL)
                try await fileIO.writeFile(data: data, to: destinationURL)
            }

            for conversationPayload in payload.conversations {
                _ = try chatArchiveService.importPayload(conversationPayload, projectID: project.id)
            }

            project.allowsSystemMemoryContext = payload.project.allowsSystemMemoryContext
            project.updatedAt = .now
            try modelContext.save()
            return project
        } catch {
            var cleanupFailures: [String] = []
            let importedConversations = ((try? modelContext.fetch(FetchDescriptor<Conversation>())) ?? [])
                .filter { $0.projectID == project.id }
            for conversation in importedConversations {
                modelContext.delete(conversation)
            }
            modelContext.delete(project)
            do {
                try modelContext.save()
            } catch {
                cleanupFailures.append("database: \(error.localizedDescription)")
            }
            do {
                try await fileIO.removeItem(at: descriptor.projectDirectoryURL)
            } catch {
                cleanupFailures.append("workspace: \(error.localizedDescription)")
            }
            if cleanupFailures.isEmpty {
                throw error
            }
            throw ProjectArchiveError.cleanupFailed(cleanupFailures.joined(separator: "; "))
        }
    }

    private func payload(for projectID: UUID) throws -> ProjectArchivePayload {
        guard let project = try modelContext.fetch(
            FetchDescriptor<Project>(predicate: #Predicate { $0.id == projectID })
        ).first else {
            throw ProjectArchiveError.projectNotFound(projectID)
        }

        let workspaceService = ProjectWorkspaceService()
        let descriptor = workspaceService.descriptor(for: project)
        let fileRecords = try workspaceService.fileEntries(for: project)
            .filter { !$0.isDirectory }
            .filter { isExportableProjectRelativePath($0.relativePath) }
            .map { entry -> ProjectArchivePayload.FileRecord in
                guard let url = workspaceService.fileURL(for: project, relativePath: entry.relativePath) else {
                    throw ProjectArchiveError.missingProjectFile(entry.relativePath)
                }
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
                return ProjectArchivePayload.FileRecord(
                    relativePath: entry.relativePath,
                    sizeBytes: (attributes[.size] as? NSNumber)?.int64Value ?? 0
                )
            }

        let conversationIDs = try modelContext.fetch(FetchDescriptor<Conversation>())
            .filter { $0.projectID == projectID }
            .sorted { $0.createdAt < $1.createdAt }
            .map(\.id)
        let chatArchiveService = ChatArchiveService(modelContext: modelContext)
        let conversationPayloads = try conversationIDs.map { try chatArchiveService.makePayload(conversationID: $0) }

        return ProjectArchivePayload(
            formatVersion: 1,
            exportedAt: .now,
            project: .init(
                title: project.title,
                createdAt: project.createdAt,
                updatedAt: project.updatedAt,
                allowsSystemMemoryContext: project.allowsSystemMemoryContext,
                summaryText: (try? String(contentsOf: descriptor.summaryFileURL, encoding: .utf8)) ?? "",
                memoryText: (try? String(contentsOf: descriptor.memoryFileURL, encoding: .utf8)) ?? ""
            ),
            files: fileRecords,
            conversations: conversationPayloads
        )
    }

    private func makeArchiveData(projectID: UUID, payload: ProjectArchivePayload) async throws -> Data {
        guard let project = try modelContext.fetch(
            FetchDescriptor<Project>(predicate: #Predicate { $0.id == projectID })
        ).first else {
            throw ProjectArchiveError.projectNotFound(projectID)
        }

        let workspaceService = ProjectWorkspaceService()
        var entries: [SimpleZipArchive.Entry] = [
            .init(path: "project.json", data: try ProjectArchiveCoders.encoder.encode(payload))
        ]

        for file in payload.files {
            guard let url = workspaceService.fileURL(for: project, relativePath: file.relativePath) else {
                throw ProjectArchiveError.missingProjectFile(file.relativePath)
            }
            entries.append(.init(path: "workspace/\(file.relativePath)", data: try await fileIO.readFile(at: url)))
        }

        return try await fileIO.makeArchive(entries: entries)
    }

    private func payload(from url: URL) async throws -> ProjectArchivePayload {
        let entries = try await archiveEntries(from: url)
        guard let payloadData = entries["project.json"] else {
            throw ProjectArchiveError.missingProjectPayload
        }
        let payload = try ProjectArchiveCoders.decoder.decode(ProjectArchivePayload.self, from: payloadData)
        guard payload.formatVersion == 1 else {
            throw ProjectArchiveError.unsupportedArchiveVersion(payload.formatVersion)
        }
        return payload
    }

    private func archiveEntries(from url: URL) async throws -> [String: Data] {
        do {
            var entriesByPath: [String: Data] = [:]
            for entry in try await fileIO.readArchiveEntries(from: url, sizeLimitBytes: 256 * 1024 * 1024) {
                if entriesByPath[entry.path] != nil {
                    throw ProjectArchiveError.duplicateArchiveEntry(entry.path)
                }
                entriesByPath[entry.path] = entry.data
            }
            return entriesByPath
        } catch {
            if let error = error as? ProjectArchiveError {
                throw error
            }
            if error is ChatTransferError {
                throw ProjectArchiveError.invalidArchive
            }
            throw error
        }
    }

    private func destinationURL(for relativePath: String, in rootDirectoryURL: URL) throws -> URL {
        let components = relativePath
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
        guard components.isEmpty == false,
              components.allSatisfy({
                  $0.isEmpty == false &&
                  $0 != "." &&
                  $0 != ".." &&
                  $0.contains("\\") == false
              }) else {
            throw ProjectArchiveError.invalidProjectPath(relativePath)
        }
        let normalizedPath = components.joined(separator: "/")
        guard isExportableProjectRelativePath(normalizedPath) else {
            throw ProjectArchiveError.reservedProjectPath(relativePath)
        }

        var url = rootDirectoryURL
        for component in components {
            url.append(path: component)
        }
        return url
    }

    private func isExportableProjectRelativePath(_ relativePath: String) -> Bool {
        let normalized = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.isEmpty == false else {
            return false
        }

        let reservedExact = Set(["summary.md", "memory.md"])
        if reservedExact.contains(normalized) {
            return false
        }

        let reservedPrefixes = ["Logs/", "Scratch/", "Exports/"]
        return reservedPrefixes.allSatisfy { !normalized.hasPrefix($0) }
    }

    private func sanitizedArchiveName(_ title: String) -> String {
        let cleaned = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let baseName = cleaned.isEmpty ? "Project" : cleaned
        return "\(baseName).ncp"
    }
}
