import SwiftUI
import SwiftData
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
import PDFKit
#else
import PhotosUI
import UIKit
import VisionKit
#endif

#if os(iOS)
enum AttachmentImportSource {
    case files
    case photos
    case camera
    case scanner
}
#endif

extension ConversationDetailView {
    func loadAvailableProjectFiles() {
        guard let project = effectiveProjectDetail else {
            availableProjectFiles = []
            return
        }

        availableProjectFiles = (try? ProjectWorkspaceService().fileEntries(for: project)) ?? []
    }

    func handleAttachmentImport(_ result: Result<[URL], Error>) {
        do {
            let urls = try result.get()
            guard urls.isEmpty == false else {
                attachmentImportErrorMessage = nil
                return
            }
            let importedAttachments = try makeAttachments(from: urls)
            applyImportedAttachments(importedAttachments)
        } catch {
            attachmentImportErrorMessage = error.localizedDescription
            submissionError = error.localizedDescription
        }
    }

    func handleDroppedAttachmentURLs(_ urls: [URL]) {
        handleAttachmentImport(.success(urls))
    }

    func applyImportedAttachments(_ attachments: [ConversationAttachment]) {
        mergePendingAttachments(attachments)
        attachmentImportErrorMessage = nil
        submissionError = nil
        if let project = effectiveProjectDetail {
            project.updatedAt = .now
            try? modelContext.save()
        }
        loadAvailableProjectFiles()
    }

    func makeAttachments(from payloads: [(data: Data, contentType: UTType, preferredName: String)]) throws -> [ConversationAttachment] {
        let materializedFiles = try materializeAttachmentPayloadFiles(from: payloads)
        return try importMaterializedAttachmentFiles(materializedFiles)
    }

    func importMaterializedAttachmentFiles(_ materializedFiles: [(url: URL, data: Data, contentType: UTType)]) throws -> [ConversationAttachment] {
        defer {
            if effectiveProjectDetail != nil {
                for file in materializedFiles {
                    try? FileManager.default.removeItem(at: file.url)
                }
            }
        }

        if let project = effectiveProjectDetail {
            let importedFiles = try ProjectWorkspaceService().importFiles(materializedFiles.map(\.url), into: project)
            return importedFiles.map {
                ConversationAttachment(
                    displayName: $0.url.lastPathComponent,
                    resolvedPath: $0.url.path(percentEncoded: false),
                    projectRelativePath: $0.relativePath,
                    fileSizeBytes: $0.fileSizeBytes,
                    contentType: $0.contentType
                )
            }
        }

        return materializedFiles.map {
            ConversationAttachment(
                displayName: $0.url.lastPathComponent,
                resolvedPath: $0.url.path(percentEncoded: false),
                fileSizeBytes: Int64($0.data.count),
                contentType: $0.contentType.identifier
            )
        }
    }

    func materializeAttachmentPayloadFiles(from payloads: [(data: Data, contentType: UTType, preferredName: String)]) throws -> [(url: URL, data: Data, contentType: UTType)] {
        let directoryURL = try attachmentImportDirectoryURL()
        var files: [(url: URL, data: Data, contentType: UTType)] = []

        for (index, payload) in payloads.enumerated() {
            let fileExtension = payload.contentType.preferredFilenameExtension ?? "jpg"
            let destinationURL = uniqueAttachmentImportURL(
                for: "\(payload.preferredName)-\(index + 1).\(fileExtension)",
                in: directoryURL
            )
            try payload.data.write(to: destinationURL, options: .atomic)
            files.append((url: destinationURL, data: payload.data, contentType: payload.contentType))
        }

        return files
    }

    func attachmentImportDirectoryURL() throws -> URL {
        let applicationSupportURL = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: Bundle.main.bundleIdentifier ?? "Nexus", directoryHint: .isDirectory)
            .appending(path: "AttachmentImports", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: applicationSupportURL, withIntermediateDirectories: true)
        return applicationSupportURL
    }

    func uniqueAttachmentImportURL(for fileName: String, in directoryURL: URL) -> URL {
        let sourceURL = URL(filePath: fileName)
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let pathExtension = sourceURL.pathExtension
        var candidate = directoryURL.appending(path: fileName, directoryHint: .notDirectory)
        var index = 2

        while FileManager.default.fileExists(atPath: candidate.path(percentEncoded: false)) {
            let nextName = pathExtension.isEmpty
                ? "\(baseName)-\(index)"
                : "\(baseName)-\(index).\(pathExtension)"
            candidate = directoryURL.appending(path: nextName, directoryHint: .notDirectory)
            index += 1
        }

        return candidate
    }

#if os(iOS)
    func beginAttachmentImport(_ source: AttachmentImportSource) {
        pendingAttachmentImportSource = source
        isManagingAttachments = false
    }

    func continuePendingAttachmentImportIfNeeded() {
        guard let pendingAttachmentImportSource else {
            return
        }
        self.pendingAttachmentImportSource = nil
        switch pendingAttachmentImportSource {
        case .files:
            isImportingAttachments = true
        case .photos:
            isPickingPhotoAttachments = true
        case .camera:
            isCapturingCameraAttachment = true
        case .scanner:
            isScanningDocumentAttachment = true
        }
    }

    func handlePhotoAttachmentSelection(_ items: [PhotosPickerItem]) {
        guard items.isEmpty == false else {
            return
        }

        Task { @MainActor in
            await importPhotoAttachmentSelection(items)
            selectedPhotoAttachmentItems = []
        }
    }

    func importPhotoAttachmentSelection(_ items: [PhotosPickerItem]) async {
        do {
            let importedAttachments = try await makeAttachments(from: items)
            applyImportedAttachments(importedAttachments)
        } catch {
            attachmentImportErrorMessage = error.localizedDescription
            submissionError = error.localizedDescription
        }
    }

    func importAttachmentPayloads(_ payloads: [(data: Data, contentType: UTType, preferredName: String)]) async {
        guard payloads.isEmpty == false else {
            return
        }

        do {
            let importedAttachments = try makeAttachments(from: payloads)
            applyImportedAttachments(importedAttachments)
        } catch {
            attachmentImportErrorMessage = error.localizedDescription
            submissionError = error.localizedDescription
        }
    }

    func makeAttachments(from items: [PhotosPickerItem]) async throws -> [ConversationAttachment] {
        let materializedFiles = try await materializePhotoAttachmentFiles(from: items)
        return try importMaterializedAttachmentFiles(materializedFiles)
    }

    func materializePhotoAttachmentFiles(from items: [PhotosPickerItem]) async throws -> [(url: URL, data: Data, contentType: UTType)] {
        let directoryURL = try attachmentImportDirectoryURL()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var files: [(url: URL, data: Data, contentType: UTType)] = []
        for (index, item) in items.enumerated() {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                continue
            }
            let contentType = item.supportedContentTypes.first(where: { $0.conforms(to: .image) }) ?? .jpeg
            let fileExtension = contentType.preferredFilenameExtension ?? "jpg"
            let baseName = "photo-\(formatter.string(from: .now))-\(index + 1)"
                .replacingOccurrences(of: ":", with: "-")
            let destinationURL = uniqueAttachmentImportURL(
                for: "\(baseName).\(fileExtension)",
                in: directoryURL
            )
            try data.write(to: destinationURL, options: .atomic)
            files.append((url: destinationURL, data: data, contentType: contentType))
        }

        return files
    }
#endif

    func makeAttachments(from urls: [URL]) throws -> [ConversationAttachment] {
        if let project = effectiveProjectDetail {
            let importedFiles = try ProjectWorkspaceService().importFiles(urls, into: project)
            return importedFiles.map {
                ConversationAttachment(
                    displayName: $0.url.lastPathComponent,
                    resolvedPath: $0.url.path(percentEncoded: false),
                    projectRelativePath: $0.relativePath,
                    fileSizeBytes: $0.fileSizeBytes,
                    contentType: $0.contentType
                )
            }
        }

        let materializedFiles = try materializeStandaloneAttachmentFiles(from: urls)
        return try importMaterializedAttachmentFiles(materializedFiles)
    }

    private func materializeStandaloneAttachmentFiles(from urls: [URL]) throws -> [(url: URL, data: Data, contentType: UTType)] {
        let directoryURL = try attachmentImportDirectoryURL()

        return try urls.map { sourceURL in
            let didStartAccessing = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if didStartAccessing {
                    sourceURL.stopAccessingSecurityScopedResource()
                }
            }

            let values = try sourceURL.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey, .isDirectoryKey])
            if values.isDirectory == true {
                throw CocoaError(.fileReadUnsupportedScheme)
            }

            let destinationURL = uniqueAttachmentImportURL(
                for: sourceURL.lastPathComponent,
                in: directoryURL
            )
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
            let data = try Data(contentsOf: destinationURL)
            let contentType = values.contentType ?? UTType(filenameExtension: destinationURL.pathExtension) ?? .data
            return (url: destinationURL, data: data, contentType: contentType)
        }
    }

    func mergePendingAttachments(_ attachments: [ConversationAttachment]) {
        for attachment in attachments where pendingAttachments.contains(where: { $0.resolvedPath == attachment.resolvedPath }) == false {
            pendingAttachments.append(attachment)
        }
    }

    func consumePendingWindowAttachmentDropIfNeeded() {
        guard let request = windowAttachmentDropController.consume(for: conversation.id) else {
            return
        }
        handleDroppedAttachmentURLs(request.urls)
    }

    func removePendingAttachment(_ attachment: ConversationAttachment) {
        pendingAttachments.removeAll { $0.id == attachment.id }
    }

    func toggleProjectFileAttachment(_ entry: ProjectWorkspaceFileEntry) {
        guard let project = effectiveProjectDetail, entry.isDirectory == false else {
            return
        }

        guard let url = ProjectWorkspaceService().fileURL(for: project, relativePath: entry.relativePath),
              FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
            return
        }
        let resolvedPath = url.path(percentEncoded: false)
        if let existing = pendingAttachments.first(where: { $0.resolvedPath == resolvedPath }) {
            removePendingAttachment(existing)
            return
        }

        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
        pendingAttachments.append(
            ConversationAttachment(
                displayName: url.lastPathComponent,
                resolvedPath: resolvedPath,
                projectRelativePath: entry.relativePath,
                fileSizeBytes: values?.fileSize.map(Int64.init),
                contentType: values?.contentType?.identifier
            )
        )
    }
}
