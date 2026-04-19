import Foundation
import SwiftData

enum LocalRuntimeModelOrigin: String, Codable, CaseIterable, Sendable {
    case importedFile
    case manualDownload
}

enum LocalRuntimeInstallState: String, Codable, CaseIterable, Sendable {
    case available
    case downloading
    case paused
    case installed
    case failed
}

enum LocalRuntimeProviderPreset: CaseIterable {
    case autoDetect
    case homebrewIntel
    case homebrewAppleSilicon

    var name: String {
        switch self {
        case .autoDetect:
            "Auto Detect Ollama"
        case .homebrewIntel:
            "Homebrew Ollama (/usr/local)"
        case .homebrewAppleSilicon:
            "Homebrew Ollama (/opt/homebrew)"
        }
    }

    var baseURL: String {
        switch self {
        case .autoDetect:
            ""
        case .homebrewIntel:
            "/usr/local/bin/ollama"
        case .homebrewAppleSilicon:
            "/opt/homebrew/bin/ollama"
        }
    }

    var notes: String {
        switch self {
        case .autoDetect:
            AppLocalization.string(
                "Let Nexus detect an installed Ollama binary automatically and manage the local model server through Ollama directly.",
                default: "Let Nexus detect an installed Ollama binary automatically and manage the local model server through Ollama directly."
            )
        case .homebrewIntel:
            AppLocalization.string(
                "Use the Intel Homebrew Ollama install at /usr/local/bin/ollama.",
                default: "Use the Intel Homebrew Ollama install at /usr/local/bin/ollama."
            )
        case .homebrewAppleSilicon:
            AppLocalization.string(
                "Use the Apple Silicon Homebrew Ollama install at /opt/homebrew/bin/ollama.",
                default: "Use the Apple Silicon Homebrew Ollama install at /opt/homebrew/bin/ollama."
            )
        }
    }
}

@Model
final class LocalRuntimeProviderSource {
    var id: UUID = UUID()
    var name: String = ""
    var baseURL: String = ""
    var notes: String?
    var isPreset: Bool = false
    var sortOrder: Int = 0
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
        id: UUID = UUID(),
        name: String,
        baseURL: String,
        notes: String? = nil,
        isPreset: Bool = false,
        sortOrder: Int = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.notes = notes
        self.isPreset = isPreset
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var normalizedBaseURL: String {
        LocalRuntimeLibraryService.normalizedEndpoint(baseURL)
    }
}

@Model
final class LocalRuntimeModelAsset {
    var id: UUID = UUID()
    var displayName: String = ""
    var runtimeModelIdentifier: String = ""
    var originRawValue: String = LocalRuntimeModelOrigin.manualDownload.rawValue
    var installStateRawValue: String = LocalRuntimeInstallState.available.rawValue
    var downloadURL: String?
    var localFilePath: String?
    var sourceLabel: String?
    var detailsText: String?
    var downloadError: String?
    var sizeBytes: Int64?
    var expectedSizeBytes: Int64?
    var downloadedBytes: Int64 = 0
    var downloadProgress: Double = 0
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
        id: UUID = UUID(),
        displayName: String,
        runtimeModelIdentifier: String,
        origin: LocalRuntimeModelOrigin,
        installState: LocalRuntimeInstallState,
        downloadURL: String? = nil,
        localFilePath: String? = nil,
        sourceLabel: String? = nil,
        detailsText: String? = nil,
        downloadError: String? = nil,
        sizeBytes: Int64? = nil,
        expectedSizeBytes: Int64? = nil,
        downloadedBytes: Int64 = 0,
        downloadProgress: Double = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.displayName = displayName
        self.runtimeModelIdentifier = runtimeModelIdentifier
        originRawValue = origin.rawValue
        installStateRawValue = installState.rawValue
        self.downloadURL = downloadURL
        self.localFilePath = localFilePath
        self.sourceLabel = sourceLabel
        self.detailsText = detailsText
        self.downloadError = downloadError
        self.sizeBytes = sizeBytes
        self.expectedSizeBytes = expectedSizeBytes
        self.downloadedBytes = downloadedBytes
        self.downloadProgress = downloadProgress
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var origin: LocalRuntimeModelOrigin {
        get { LocalRuntimeModelOrigin(rawValue: originRawValue) ?? .manualDownload }
        set { originRawValue = newValue.rawValue }
    }

    var installState: LocalRuntimeInstallState {
        get { LocalRuntimeInstallState(rawValue: installStateRawValue) ?? .available }
        set { installStateRawValue = newValue.rawValue }
    }

    var isInstalled: Bool {
        installState == .installed && (localFilePath ?? "").isEmpty == false
    }

    var fileName: String {
        if let localFilePath, localFilePath.isEmpty == false {
            return URL(fileURLWithPath: localFilePath).lastPathComponent
        }
        if let downloadURL, let url = URL(string: downloadURL) {
            let component = url.lastPathComponent
            if component.isEmpty == false {
                return component
            }
        }
        return displayName
    }
}

enum LocalRuntimeLibraryError: LocalizedError {
    case invalidURL
    case emptyName
    case emptyModelIdentifier
    case modelHasNoDownloadURL
    case fileImportFailed
    case missingLocalModelFile

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            AppLocalization.string("The provided URL is invalid.", default: "The provided URL is invalid.")
        case .emptyName:
            AppLocalization.string("Enter a name before saving this item.", default: "Enter a name before saving this item.")
        case .emptyModelIdentifier:
            AppLocalization.string("Enter a runtime model identifier before saving this item.", default: "Enter a runtime model identifier before saving this item.")
        case .modelHasNoDownloadURL:
            AppLocalization.string("This model does not have a download URL yet.", default: "This model does not have a download URL yet.")
        case .fileImportFailed:
            AppLocalization.string("The selected file could not be imported.", default: "The selected file could not be imported.")
        case .missingLocalModelFile:
            AppLocalization.string("The local model file is missing. Re-import or download it again.", default: "The local model file is missing. Re-import or download it again.")
        }
    }
}

enum LocalRuntimeLibraryService {
    @MainActor
    static func ensureBootstrapData(modelContext: ModelContext) throws {
        normalizeInterruptedDownloads(modelContext: modelContext)
        repairMissingLocalFileReferences(modelContext: modelContext)
        LocalRuntimeBackgroundDownloadService.shared.bootstrapIfNeeded()

        let descriptor = FetchDescriptor<LocalRuntimeProviderSource>(
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
        )
        let existingSources = try modelContext.fetch(descriptor)

        for (index, preset) in LocalRuntimeProviderPreset.allCases.enumerated() {
            let existing = existingSources.first {
                $0.isPreset && $0.name == preset.name
            }

            if let existing {
                existing.baseURL = preset.baseURL
                existing.notes = preset.notes
                existing.sortOrder = index
                existing.updatedAt = .now
            } else {
                modelContext.insert(
                    LocalRuntimeProviderSource(
                        name: preset.name,
                        baseURL: preset.baseURL,
                        notes: preset.notes,
                        isPreset: true,
                        sortOrder: index
                    )
                )
            }
        }

        try modelContext.save()
    }

    @MainActor
    static func addSource(
        name: String,
        baseURL: String,
        notes: String?,
        modelContext: ModelContext
    ) throws -> LocalRuntimeProviderSource {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBaseURL = normalizedEndpoint(baseURL)
        let trimmedNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)

        guard trimmedName.isEmpty == false else {
            throw LocalRuntimeLibraryError.emptyName
        }

        let source = LocalRuntimeProviderSource(
            name: trimmedName,
            baseURL: trimmedBaseURL,
            notes: trimmedNotes?.isEmpty == true ? nil : trimmedNotes,
            isPreset: false,
            sortOrder: 1000
        )
        modelContext.insert(source)
        try modelContext.save()
        return source
    }

    @MainActor
    static func updateSource(
        _ source: LocalRuntimeProviderSource,
        name: String,
        baseURL: String,
        notes: String?,
        modelContext: ModelContext
    ) throws {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBaseURL = normalizedEndpoint(baseURL)
        let trimmedNotes = notes?.trimmingCharacters(in: .whitespacesAndNewlines)

        guard trimmedName.isEmpty == false else {
            throw LocalRuntimeLibraryError.emptyName
        }

        source.name = trimmedName
        source.baseURL = trimmedBaseURL
        source.notes = trimmedNotes?.isEmpty == true ? nil : trimmedNotes
        source.updatedAt = .now
        try modelContext.save()
    }

    @MainActor
    static func removeSource(_ source: LocalRuntimeProviderSource, modelContext: ModelContext) throws {
        guard source.isPreset == false else {
            return
        }
        modelContext.delete(source)
        try modelContext.save()
    }

    @MainActor
    static func createDownloadEntry(
        displayName: String,
        runtimeModelIdentifier: String,
        downloadURL: String,
        sourceLabel: String?,
        detailsText: String?,
        modelContext: ModelContext
    ) throws -> LocalRuntimeModelAsset {
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedIdentifier = runtimeModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDownloadURL = downloadURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSourceLabel = sourceLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDetails = detailsText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedDownloadURL = validatedRemoteDownloadURL(trimmedDownloadURL)

        guard trimmedName.isEmpty == false else {
            throw LocalRuntimeLibraryError.emptyName
        }
        guard trimmedIdentifier.isEmpty == false else {
            throw LocalRuntimeLibraryError.emptyModelIdentifier
        }
        guard let normalizedDownloadURL else {
            throw LocalRuntimeLibraryError.invalidURL
        }

        let descriptor = FetchDescriptor<LocalRuntimeModelAsset>()
        let existingModels = try modelContext.fetch(descriptor)
        if let existingModel = existingModels.first(where: {
            ($0.downloadURL ?? "").caseInsensitiveCompare(trimmedDownloadURL) == .orderedSame ||
            $0.runtimeModelIdentifier.caseInsensitiveCompare(trimmedIdentifier) == .orderedSame
        }) {
            existingModel.displayName = trimmedName
            existingModel.runtimeModelIdentifier = trimmedIdentifier
            existingModel.origin = .manualDownload
            existingModel.installState = .available
            existingModel.downloadURL = normalizedDownloadURL.absoluteString
            existingModel.localFilePath = nil
            existingModel.sourceLabel = trimmedSourceLabel?.isEmpty == true ? nil : trimmedSourceLabel
            existingModel.detailsText = trimmedDetails?.isEmpty == true ? nil : trimmedDetails
            existingModel.downloadError = nil
            existingModel.sizeBytes = nil
            existingModel.expectedSizeBytes = nil
            existingModel.downloadedBytes = 0
            existingModel.downloadProgress = 0
            existingModel.updatedAt = .now
            try modelContext.save()
            return existingModel
        }

        let model = LocalRuntimeModelAsset(
            displayName: trimmedName,
            runtimeModelIdentifier: trimmedIdentifier,
            origin: .manualDownload,
            installState: .available,
            downloadURL: normalizedDownloadURL.absoluteString,
            sourceLabel: trimmedSourceLabel?.isEmpty == true ? nil : trimmedSourceLabel,
            detailsText: trimmedDetails?.isEmpty == true ? nil : trimmedDetails
        )
        modelContext.insert(model)
        try modelContext.save()
        return model
    }

    @MainActor
    static func importModel(
        from sourceURL: URL,
        modelContext: ModelContext
    ) throws -> LocalRuntimeModelAsset {
        let hasScopedAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if hasScopedAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let destinationURL = try uniqueDestinationURL(
            preferredFileName: sanitizedFileName(sourceURL.lastPathComponent)
        )
        do {
            try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
        } catch {
            throw LocalRuntimeLibraryError.fileImportFailed
        }

        let attributes = try? FileManager.default.attributesOfItem(atPath: destinationURL.path)
        let size = fileSizeInBytes(from: attributes)
        let displayName = sourceURL.deletingPathExtension().lastPathComponent
        let runtimeIdentifier = suggestedRuntimeIdentifier(for: displayName)

        let descriptor = FetchDescriptor<LocalRuntimeModelAsset>()
        let existingModels = try modelContext.fetch(descriptor)
        if let existingModel = existingModels.first(where: {
            ($0.localFilePath ?? "").caseInsensitiveCompare(destinationURL.path) == .orderedSame ||
            $0.runtimeModelIdentifier.caseInsensitiveCompare(runtimeIdentifier) == .orderedSame
        }) {
            let previousPath = existingModel.localFilePath
            existingModel.displayName = displayName
            existingModel.runtimeModelIdentifier = runtimeIdentifier
            existingModel.origin = .importedFile
            existingModel.installState = .available
            existingModel.downloadURL = nil
            existingModel.localFilePath = destinationURL.path
            existingModel.sourceLabel = AppLocalization.string("Imported File", default: "Imported File")
            existingModel.sizeBytes = size
            existingModel.expectedSizeBytes = size
            existingModel.downloadedBytes = size ?? 0
            existingModel.downloadProgress = size == nil ? 0 : 1
            existingModel.downloadError = nil
            existingModel.updatedAt = .now
            try modelContext.save()
            if let previousPath,
               previousPath.caseInsensitiveCompare(destinationURL.path) != .orderedSame,
               FileManager.default.fileExists(atPath: previousPath) {
                try? FileManager.default.removeItem(atPath: previousPath)
            }
            return existingModel
        }

        let model = LocalRuntimeModelAsset(
            displayName: displayName,
            runtimeModelIdentifier: runtimeIdentifier,
            origin: .importedFile,
            installState: .available,
            localFilePath: destinationURL.path,
            sourceLabel: AppLocalization.string("Imported File", default: "Imported File"),
            sizeBytes: size,
            expectedSizeBytes: size,
            downloadedBytes: size ?? 0,
            downloadProgress: size == nil ? 0 : 1
        )
        modelContext.insert(model)
        try modelContext.save()
        return model
    }

    @MainActor
    static func downloadModel(_ model: LocalRuntimeModelAsset, modelContext: ModelContext) async throws {
        try await LocalRuntimeBackgroundDownloadService.shared.startDownload(for: model)
    }

    @MainActor
    static func pauseDownload(_ model: LocalRuntimeModelAsset, modelContext: ModelContext) async {
        await LocalRuntimeBackgroundDownloadService.shared.pauseDownload(for: model)
    }

    @MainActor
    static func resumeDownload(_ model: LocalRuntimeModelAsset, modelContext: ModelContext) async throws {
        try await LocalRuntimeBackgroundDownloadService.shared.startDownload(for: model)
    }

    @MainActor
    static func installModel(
        _ model: LocalRuntimeModelAsset,
        executablePathHint: String?,
        modelContext: ModelContext
    ) async throws {
        guard let localFilePath = model.localFilePath,
              localFilePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
              FileManager.default.fileExists(atPath: localFilePath) else {
            throw LocalRuntimeLibraryError.missingLocalModelFile
        }

        model.installState = .downloading
        model.downloadError = nil
        model.updatedAt = .now
        try modelContext.save()

        do {
            model.installState = .installed
            model.downloadError = nil
            model.updatedAt = .now
            try modelContext.save()
        } catch {
            model.installState = .failed
            model.downloadError = error.localizedDescription
            model.updatedAt = .now
            try? modelContext.save()
            throw error
        }
    }

    @MainActor
    static func uninstallModel(
        _ model: LocalRuntimeModelAsset,
        executablePathHint: String?,
        modelContext: ModelContext
    ) async throws {
        await LocalRuntimeBackgroundDownloadService.shared.cancelDownload(for: model, preserveResumeData: false)
        if let localFilePath = model.localFilePath, localFilePath.isEmpty == false {
            let fileURL = URL(fileURLWithPath: localFilePath)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
        }

        if (model.downloadURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            modelContext.delete(model)
        } else {
            model.localFilePath = nil
            model.installState = .available
            model.downloadError = nil
            model.updatedAt = .now
        }

        try modelContext.save()
    }

    @MainActor
    static func removeModel(
        _ model: LocalRuntimeModelAsset,
        executablePathHint: String?,
        modelContext: ModelContext
    ) async throws {
        await LocalRuntimeBackgroundDownloadService.shared.cancelDownload(for: model, preserveResumeData: false)
        if let localFilePath = model.localFilePath, localFilePath.isEmpty == false {
            let fileURL = URL(fileURLWithPath: localFilePath)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
        modelContext.delete(model)
        try modelContext.save()
    }

    @MainActor
    static func applySource(
        _ source: LocalRuntimeProviderSource,
        to settings: ModelServiceSettings,
        modelContext: ModelContext,
        makeActiveProvider: Bool = true
    ) throws {
        settings.externalLocalEndpoint = source.normalizedBaseURL
        if makeActiveProvider {
            settings.activeSource = .localModelServer
        }
        settings.updatedAt = .now
        try modelContext.save()
    }

    @MainActor
    static func applyModel(
        _ model: LocalRuntimeModelAsset,
        to settings: ModelServiceSettings,
        modelContext: ModelContext,
        makeActiveProvider: Bool = true
    ) throws {
        settings.appleManagedLocalModelIdentifier = model.runtimeModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if makeActiveProvider {
            settings.activeSource = .onDeviceModels
        }
        settings.updatedAt = .now
        try modelContext.save()
    }

    static func normalizedEndpoint(_ rawValue: String) -> String {
        rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func validatedRemoteDownloadURL(_ rawValue: String) -> URL? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              url.absoluteURL == url,
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host?.isEmpty == false else {
            return nil
        }
        return url
    }

    static func fileSizeInBytes(from attributes: [FileAttributeKey: Any]?) -> Int64? {
        guard let rawSize = attributes?[.size] else {
            return nil
        }
        if let size = rawSize as? Int64 {
            return size
        }
        if let size = rawSize as? NSNumber {
            return size.int64Value
        }
        if let size = rawSize as? Int {
            return Int64(size)
        }
        return nil
    }

    static func suggestedRuntimeIdentifier(for name: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.:"))
        let lowered = name.lowercased()
        let mappedScalars = lowered.unicodeScalars.map { scalar -> Character in
            allowed.contains(scalar) ? Character(scalar) : "-"
        }
        let rawIdentifier = String(mappedScalars)
        let squashed = rawIdentifier.replacingOccurrences(
            of: "-+",
            with: "-",
            options: .regularExpression
        )
        return squashed.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    static func storageFootprint(for models: [LocalRuntimeModelAsset]) -> Int64 {
        models.reduce(into: 0) { partialResult, model in
            partialResult += model.sizeBytes ?? 0
        }
    }

    static func formattedByteCount(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    @MainActor
    static func repairMissingLocalFileReferences(modelContext: ModelContext) {
        let descriptor = FetchDescriptor<LocalRuntimeModelAsset>()
        let models = (try? modelContext.fetch(descriptor)) ?? []
        guard models.isEmpty == false else {
            return
        }

        let fileManager = FileManager.default
        guard let modelsDirectory = try? modelsDirectoryURL(),
              let enumerator = fileManager.enumerator(
                at: modelsDirectory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
              ) else {
            return
        }

        let availableFiles = (enumerator.allObjects as? [URL] ?? []).filter { url in
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
            return values?.isRegularFile == true
        }

        var didMutate = false
        for model in models {
            if let localFilePath = model.localFilePath,
               localFilePath.isEmpty == false,
               fileManager.fileExists(atPath: localFilePath) {
                continue
            }

            guard let recoveredURL = recoveredLocalFileURL(for: model, from: availableFiles) else {
                continue
            }

            model.localFilePath = recoveredURL.path
            if model.installState == .failed {
                model.installState = .available
            }
            model.downloadError = nil
            model.updatedAt = .now
            didMutate = true
        }

        if didMutate {
            try? modelContext.save()
        }
    }

    private static func uniqueDestinationURL(preferredFileName: String) throws -> URL {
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

    private static func sanitizedFileName(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalidCharacters = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let scalars = trimmed.unicodeScalars.map { scalar -> Character in
            invalidCharacters.contains(scalar) ? "-" : Character(scalar)
        }
        let candidate = String(scalars)
        return candidate.isEmpty ? "model.gguf" : candidate
    }

    private static func recoveredLocalFileURL(
        for model: LocalRuntimeModelAsset,
        from files: [URL]
    ) -> URL? {
        let expectedName = model.fileName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sanitizedExpectedName = sanitizedFileName(model.fileName).lowercased()
        let modelIdentifier = model.runtimeModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let displayIdentifier = suggestedRuntimeIdentifier(for: model.displayName).lowercased()

        let candidates = files.filter { fileURL in
            let fileName = fileURL.lastPathComponent.lowercased()
            let stemIdentifier = suggestedRuntimeIdentifier(for: fileURL.deletingPathExtension().lastPathComponent).lowercased()

            if expectedName.isEmpty == false, fileName == expectedName {
                return true
            }
            if sanitizedExpectedName.isEmpty == false, fileName == sanitizedExpectedName {
                return true
            }
            if modelIdentifier.isEmpty == false, stemIdentifier == modelIdentifier {
                return true
            }
            if displayIdentifier.isEmpty == false, stemIdentifier == displayIdentifier {
                return true
            }
            if modelIdentifier.isEmpty == false, fileName.contains(modelIdentifier) {
                return true
            }
            return false
        }

        if let exactExpected = candidates.first(where: { $0.lastPathComponent.lowercased() == expectedName }) {
            return exactExpected
        }
        if let exactIdentifier = candidates.first(where: {
            suggestedRuntimeIdentifier(for: $0.deletingPathExtension().lastPathComponent).lowercased() == modelIdentifier
        }) {
            return exactIdentifier
        }
        return candidates.count == 1 ? candidates.first : nil
    }

    private static func modelsDirectoryURL() throws -> URL {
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

    @MainActor
    private static func normalizeInterruptedDownloads(modelContext: ModelContext) {
        let descriptor = FetchDescriptor<LocalRuntimeModelAsset>()
        let models = (try? modelContext.fetch(descriptor)) ?? []
        for model in models where model.installState == .downloading {
            if let localFilePath = model.localFilePath,
               FileManager.default.fileExists(atPath: localFilePath) {
                model.installState = .available
                model.downloadedBytes = model.sizeBytes ?? model.downloadedBytes
                model.downloadProgress = 1
            } else if (model.downloadURL ?? "").isEmpty {
                model.installState = .failed
                model.localFilePath = nil
            }
            model.updatedAt = .now
        }
        try? modelContext.save()
    }
}
