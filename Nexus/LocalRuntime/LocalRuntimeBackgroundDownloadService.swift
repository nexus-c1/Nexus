import Foundation
import OSLog
import SwiftData
#if os(iOS)
import UIKit
#endif

struct LocalRuntimeTemporaryFileReport: Sendable {
    struct Item: Identifiable, Sendable {
        let path: String
        let sizeBytes: Int64

        var id: String { path }
    }

    let items: [Item]

    var itemCount: Int { items.count }
    var totalBytes: Int64 { items.reduce(into: 0) { $0 += $1.sizeBytes } }
}

final class LocalRuntimeBackgroundDownloadService: NSObject, URLSessionDownloadDelegate, URLSessionTaskDelegate {
    static let shared = LocalRuntimeBackgroundDownloadService()

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "LocalRuntimeDownload")
    private static let sessionIdentifier = "\(Bundle.main.bundleIdentifier ?? "com.nexus.Nexus").local-runtime-download"

    private let modelContainer = PersistenceController.sharedModelContainer
    private var hasBootstrapped = false
    private var pendingBackgroundEventsCompletionHandler: (() -> Void)?
    private var lastPersistedProgressByModelID: [UUID: Double] = [:]

    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.waitsForConnectivity = true
        configuration.allowsCellularAccess = true
        configuration.allowsExpensiveNetworkAccess = true
        configuration.allowsConstrainedNetworkAccess = true
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 7 * 24 * 60 * 60
        configuration.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()

    private override init() {
        super.init()
    }

    func bootstrapIfNeeded() {
        guard hasBootstrapped == false else {
            return
        }
        hasBootstrapped = true
        _ = session
        reconcilePersistedState()
    }

    @MainActor
    func inspectTemporaryFiles() async -> LocalRuntimeTemporaryFileReport {
        bootstrapIfNeeded()
        let activeTasks = await activeDownloadTaskCount()
        var items: [LocalRuntimeTemporaryFileReport.Item] = []

        items.append(contentsOf: scanDirectory(try? downloadStateDirectoryURL()) { url in
            url.pathExtension == "resume"
        })
        items.append(contentsOf: scanDirectory(try? modelsDirectoryURL()) { url in
            url.pathExtension == "partial"
        })
        items.append(contentsOf: scanDirectory(URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)) { url in
            let name = url.lastPathComponent
            guard name.hasPrefix("CFNetworkDownload") else {
                return false
            }
            if activeTasks > 0 {
                let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
                let modifiedAt = attributes?[.modificationDate] as? Date
                return modifiedAt.map { Date().timeIntervalSince($0) > 15 * 60 } ?? false
            }
            return true
        })

        let deduplicated = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        return LocalRuntimeTemporaryFileReport(items: deduplicated.values.sorted { $0.path < $1.path })
    }

    @MainActor
    func removeTemporaryFiles() async throws -> LocalRuntimeTemporaryFileReport {
        let report = await inspectTemporaryFiles()
        var removedItems: [LocalRuntimeTemporaryFileReport.Item] = []
        for item in report.items {
            do {
                try FileManager.default.removeItem(atPath: item.path)
                removedItems.append(item)
            } catch {
                Self.logger.error("Failed to remove temporary file at \(item.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        return LocalRuntimeTemporaryFileReport(items: removedItems)
    }

    func handleBackgroundSessionEvents(
        identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard identifier == Self.sessionIdentifier else {
            completionHandler()
            return
        }
        if let existingHandler = pendingBackgroundEventsCompletionHandler {
            existingHandler()
        }
        pendingBackgroundEventsCompletionHandler = completionHandler
        bootstrapIfNeeded()
    }

    @MainActor
    func startDownload(for model: LocalRuntimeModelAsset) async throws {
        bootstrapIfNeeded()

        let trimmedURL = (model.downloadURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let remoteURL = URL(string: trimmedURL) else {
            throw LocalRuntimeLibraryError.modelHasNoDownloadURL
        }

        if let existingTask = await downloadTask(for: model.id) {
            if existingTask.state == .running {
                return
            }
            existingTask.resume()
            model.installState = .downloading
            model.downloadError = nil
            model.updatedAt = .now
            try? modelContext.save()
            LocalRuntimeDownloadTaskController.shared.beginTrackingDownload(
                modelID: model.id,
                modelName: model.displayName
            )
            return
        }

        let resumeDataURL = resumeDataURL(for: model.id)
        let task: URLSessionDownloadTask
        if let resumeData = try? Data(contentsOf: resumeDataURL), resumeData.isEmpty == false {
            task = session.downloadTask(withResumeData: resumeData)
            try? FileManager.default.removeItem(at: resumeDataURL)
        } else {
            if let existingLocalFilePath = model.localFilePath, existingLocalFilePath.isEmpty == false {
                try? FileManager.default.removeItem(atPath: existingLocalFilePath)
            }
            model.localFilePath = nil
            model.downloadedBytes = 0
            model.downloadProgress = 0
            model.expectedSizeBytes = model.sizeBytes

            var request = URLRequest(url: remoteURL)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            task = session.downloadTask(with: request)
        }

        task.taskDescription = model.id.uuidString
        model.installState = .downloading
        model.downloadError = nil
        model.updatedAt = .now
        try modelContext.save()
        LocalRuntimeDownloadTaskController.shared.beginTrackingDownload(
            modelID: model.id,
            modelName: model.displayName
        )
        task.resume()
    }

    @MainActor
    func pauseDownload(for model: LocalRuntimeModelAsset) async {
        bootstrapIfNeeded()
        guard let task = await downloadTask(for: model.id) else {
            if FileManager.default.fileExists(atPath: resumeDataURL(for: model.id).path) {
                model.installState = .paused
                model.updatedAt = .now
                try? modelContext.save()
                LocalRuntimeDownloadTaskController.shared.pauseTrackingDownload(modelID: model.id)
            }
            return
        }

        task.suspend()
        model.installState = .paused
        model.downloadError = nil
        model.updatedAt = .now
        try? modelContext.save()
        LocalRuntimeDownloadTaskController.shared.pauseTrackingDownload(modelID: model.id)
    }

    @MainActor
    func cancelDownload(for model: LocalRuntimeModelAsset, preserveResumeData: Bool) async {
        bootstrapIfNeeded()
        if let task = await downloadTask(for: model.id) {
            if preserveResumeData, let downloadTask = task as? URLSessionDownloadTask {
                if let resumeData = await downloadTask.cancelByProducingResumeData(),
                   resumeData.isEmpty == false {
                    try? resumeData.write(to: self.resumeDataURL(for: model.id), options: .atomic)
                }
            } else {
                task.cancel()
            }
        }
        if preserveResumeData == false {
            try? FileManager.default.removeItem(at: resumeDataURL(for: model.id))
            if model.isInstalled == false {
                model.installState = .available
            }
        }
        model.downloadError = nil
        model.updatedAt = .now
        try? modelContext.save()
        lastPersistedProgressByModelID.removeValue(forKey: model.id)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let modelID = modelID(for: downloadTask) else {
            return
        }

        Task { @MainActor in
            guard let model = fetchModel(id: modelID) else {
                return
            }

            let expectedBytes = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil
            model.installState = .downloading
            model.downloadedBytes = totalBytesWritten
            if let expectedBytes {
                model.expectedSizeBytes = expectedBytes
                model.downloadProgress = min(1, Double(totalBytesWritten) / Double(expectedBytes))
            } else {
                model.downloadProgress = 0
            }

            let lastPersistedProgress = lastPersistedProgressByModelID[modelID] ?? -1
            let shouldPersist = abs(model.downloadProgress - lastPersistedProgress) >= 0.01
                || totalBytesWritten == totalBytesExpectedToWrite
                || totalBytesWritten == 0

            guard shouldPersist else {
                return
            }

            lastPersistedProgressByModelID[modelID] = model.downloadProgress
            model.updatedAt = .now
            try? modelContext.save()
            LocalRuntimeDownloadTaskController.shared.updateDownloadProgress(
                modelID: modelID,
                modelName: model.displayName,
                downloadedBytes: totalBytesWritten,
                expectedBytes: expectedBytes
            )
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let modelID = modelID(for: downloadTask) else {
            return
        }

        let stagedURL: URL
        do {
            stagedURL = try stagedDownloadURL(for: modelID)
            try finalizeDownloadedFile(from: location, to: stagedURL)
        } catch {
            Task { @MainActor in
                if let model = fetchModel(id: modelID) {
                    model.installState = .failed
                    model.downloadError = error.localizedDescription
                    model.updatedAt = .now
                    try? modelContext.save()
                    LocalRuntimeDownloadTaskController.shared.finishTrackingDownload(modelID: modelID, success: false)
                }
            }
            return
        }

        Task { @MainActor in
            guard let model = fetchModel(id: modelID) else {
                try? FileManager.default.removeItem(at: stagedURL)
                return
            }

            do {
                let destinationURL = try uniqueDestinationURL(preferredFileName: sanitizedFileName(model.fileName))
                try finalizeDownloadedFile(from: stagedURL, to: destinationURL)

                let attributes = try? FileManager.default.attributesOfItem(atPath: destinationURL.path)
                let size = (attributes?[.size] as? NSNumber)?.int64Value ?? model.expectedSizeBytes

                model.localFilePath = destinationURL.path
                model.sizeBytes = size
                model.expectedSizeBytes = size ?? model.expectedSizeBytes
                model.downloadedBytes = size ?? model.downloadedBytes
                model.downloadProgress = 1
                model.installState = .available
                model.downloadError = nil
                model.updatedAt = .now
                try modelContext.save()
                try? FileManager.default.removeItem(at: resumeDataURL(for: modelID))
                lastPersistedProgressByModelID.removeValue(forKey: modelID)
                LocalRuntimeDownloadTaskController.shared.finishTrackingDownload(modelID: modelID, success: true)
            } catch {
                try? FileManager.default.removeItem(at: stagedURL)
                model.installState = .failed
                model.downloadError = error.localizedDescription
                model.updatedAt = .now
                try? modelContext.save()
                LocalRuntimeDownloadTaskController.shared.finishTrackingDownload(modelID: modelID, success: false)
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let modelID = modelID(for: task) else {
            finishBackgroundEventsIfNeeded()
            return
        }

        guard let error else {
            finishBackgroundEventsIfNeeded()
            return
        }

        Task { @MainActor in
            guard let model = fetchModel(id: modelID) else {
                finishBackgroundEventsIfNeeded()
                return
            }

            let nsError = error as NSError
            let resumeData = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data

            if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
                if let resumeData, resumeData.isEmpty == false {
                    try? resumeData.write(to: resumeDataURL(for: modelID), options: .atomic)
                    model.installState = .paused
                } else if model.isInstalled == false {
                    model.installState = .available
                }
                model.downloadError = nil
                model.updatedAt = .now
                try? modelContext.save()
                LocalRuntimeDownloadTaskController.shared.pauseTrackingDownload(modelID: modelID)
                finishBackgroundEventsIfNeeded()
                return
            }

            if let resumeData, resumeData.isEmpty == false {
                try? resumeData.write(to: resumeDataURL(for: modelID), options: .atomic)
                model.installState = .paused
                model.downloadError = error.localizedDescription
                model.updatedAt = .now
                try? modelContext.save()
                LocalRuntimeDownloadTaskController.shared.pauseTrackingDownload(modelID: modelID)
                finishBackgroundEventsIfNeeded()
                return
            } else {
                model.installState = .failed
            }
            model.downloadError = error.localizedDescription
            model.updatedAt = .now
            try? modelContext.save()
            LocalRuntimeDownloadTaskController.shared.finishTrackingDownload(modelID: modelID, success: false)
            finishBackgroundEventsIfNeeded()
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        finishBackgroundEventsIfNeeded()
    }

    @MainActor
    private var modelContext: ModelContext {
        modelContainer.mainContext
    }

    private func modelID(for task: URLSessionTask) -> UUID? {
        guard let rawValue = task.taskDescription, rawValue.isEmpty == false else {
            return nil
        }
        return UUID(uuidString: rawValue)
    }

    @MainActor
    private func fetchModel(id: UUID) -> LocalRuntimeModelAsset? {
        let descriptor = FetchDescriptor<LocalRuntimeModelAsset>(
            predicate: #Predicate { model in
                model.id == id
            }
        )
        return try? modelContext.fetch(descriptor).first
    }

    private func reconcilePersistedState() {
        session.getAllTasks { [weak self] tasks in
            guard let self else {
                return
            }

            Task { @MainActor in
                let descriptor = FetchDescriptor<LocalRuntimeModelAsset>()
                let models = (try? self.modelContext.fetch(descriptor)) ?? []

                for model in models {
                    if let task = tasks.first(where: { self.modelID(for: $0) == model.id }) {
                        if task.state == .suspended {
                            if model.isInstalled == false {
                                model.installState = .paused
                                model.downloadError = nil
                                LocalRuntimeDownloadTaskController.shared.pauseTrackingDownload(modelID: model.id)
                            }
                        } else {
                            model.installState = .downloading
                            model.downloadError = nil
                            LocalRuntimeDownloadTaskController.shared.beginTrackingDownload(
                                modelID: model.id,
                                modelName: model.displayName
                            )
                            LocalRuntimeDownloadTaskController.shared.updateDownloadProgress(
                                modelID: model.id,
                                modelName: model.displayName,
                                downloadedBytes: model.downloadedBytes,
                                expectedBytes: model.expectedSizeBytes
                            )
                        }
                    } else if FileManager.default.fileExists(atPath: self.resumeDataURL(for: model.id).path) {
                        if model.isInstalled == false {
                            model.installState = .paused
                            LocalRuntimeDownloadTaskController.shared.pauseTrackingDownload(modelID: model.id)
                        }
                    } else if model.installState == .downloading, model.isInstalled == false {
                        model.installState = (model.downloadURL ?? "").isEmpty ? .failed : .available
                        LocalRuntimeDownloadTaskController.shared.finishTrackingDownload(modelID: model.id, success: false)
                    }
                }

                try? self.modelContext.save()
            }
        }
    }

    @MainActor
    private func downloadTask(for modelID: UUID) async -> URLSessionTask? {
        await withCheckedContinuation { continuation in
            session.getAllTasks { tasks in
                let task = tasks.first { task in
                    task.taskDescription == modelID.uuidString
                }
                DispatchQueue.main.async {
                    continuation.resume(returning: task)
                }
            }
        }
    }

    private func finishBackgroundEventsIfNeeded() {
        guard let handler = pendingBackgroundEventsCompletionHandler else {
            return
        }
        pendingBackgroundEventsCompletionHandler = nil
        handler()
    }

    @MainActor
    private func activeDownloadTaskCount() async -> Int {
        await withCheckedContinuation { continuation in
            session.getAllTasks { tasks in
                let count = tasks.filter { task in
                    task.taskDescription?.isEmpty == false
                }.count
                DispatchQueue.main.async {
                    continuation.resume(returning: count)
                }
            }
        }
    }

    private func scanDirectory(
        _ directoryURL: URL?,
        matching predicate: (URL) -> Bool
    ) -> [LocalRuntimeTemporaryFileReport.Item] {
        guard let directoryURL else {
            return []
        }
        let fileManager = FileManager.default
        let enumerator = fileManager.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )

        var items: [LocalRuntimeTemporaryFileReport.Item] = []
        while let candidate = enumerator?.nextObject() as? URL {
            guard predicate(candidate) else {
                continue
            }
            let values = try? candidate.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values?.isRegularFile == true else {
                continue
            }
            let size = Int64(values?.fileSize ?? 0)
            items.append(.init(path: candidate.path, sizeBytes: size))
        }
        return items
    }

    private func resumeDataURL(for modelID: UUID) -> URL {
        (try? downloadStateDirectoryURL())?.appending(path: "\(modelID.uuidString).resume")
        ?? URL(fileURLWithPath: NSTemporaryDirectory()).appending(path: "\(modelID.uuidString).resume")
    }

    private func downloadStateDirectoryURL() throws -> URL {
        let baseDirectory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let bundleName = Bundle.main.bundleIdentifier ?? "Nexus"
        let directory = baseDirectory
            .appending(path: bundleName, directoryHint: .isDirectory)
            .appending(path: "LocalRuntime", directoryHint: .isDirectory)
            .appending(path: "DownloadState", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func modelsDirectoryURL() throws -> URL {
        let baseDirectory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let bundleName = Bundle.main.bundleIdentifier ?? "Nexus"
        let runtimeDirectory = baseDirectory
            .appending(path: bundleName, directoryHint: .isDirectory)
            .appending(path: "LocalRuntime", directoryHint: .isDirectory)
            .appending(path: "Models", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: runtimeDirectory, withIntermediateDirectories: true)
        return runtimeDirectory
    }

    private func uniqueDestinationURL(preferredFileName: String) throws -> URL {
        let directoryURL = try modelsDirectoryURL()
        let baseName = preferredFileName.isEmpty ? "model.gguf" : preferredFileName
        let fileExtension = URL(fileURLWithPath: baseName).pathExtension
        let stem = URL(fileURLWithPath: baseName).deletingPathExtension().lastPathComponent

        var candidateURL = directoryURL.appending(path: baseName)
        var counter = 1
        while FileManager.default.fileExists(atPath: candidateURL.path) {
            let nextName: String
            if fileExtension.isEmpty {
                nextName = "\(stem)-\(counter)"
            } else {
                nextName = "\(stem)-\(counter).\(fileExtension)"
            }
            candidateURL = directoryURL.appending(path: nextName)
            counter += 1
        }
        return candidateURL
    }

    private func stagedDownloadsDirectoryURL() throws -> URL {
        let baseDirectory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let bundleName = Bundle.main.bundleIdentifier ?? "Nexus"
        let directory = baseDirectory
            .appending(path: bundleName, directoryHint: .isDirectory)
            .appending(path: "LocalRuntime", directoryHint: .isDirectory)
            .appending(path: "StagedDownloads", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func stagedDownloadURL(for modelID: UUID) throws -> URL {
        try stagedDownloadsDirectoryURL().appending(path: "\(modelID.uuidString).staged-download")
    }

    private func finalizeDownloadedFile(from temporaryURL: URL, to destinationURL: URL) throws {
        let fileManager = FileManager.default
        let destinationDirectory = destinationURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)

        if fileManager.fileExists(atPath: destinationURL.path) {
            try fileManager.removeItem(at: destinationURL)
        }

        do {
            try fileManager.moveItem(at: temporaryURL, to: destinationURL)
        } catch {
            if fileManager.fileExists(atPath: destinationURL.path) {
                try? fileManager.removeItem(at: destinationURL)
            }
            try fileManager.copyItem(at: temporaryURL, to: destinationURL)
            try? fileManager.removeItem(at: temporaryURL)
        }
    }

    private func sanitizedFileName(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalidCharacters = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let scalars = trimmed.unicodeScalars.map { scalar -> Character in
            invalidCharacters.contains(scalar) ? "-" : Character(scalar)
        }
        let candidate = String(scalars)
        return candidate.isEmpty ? "model.gguf" : candidate
    }
}

#if os(iOS)
final class LocalRuntimeApplicationDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        LocalRuntimeBackgroundDownloadService.shared.handleBackgroundSessionEvents(
            identifier: identifier,
            completionHandler: completionHandler
        )
    }
}
#endif
