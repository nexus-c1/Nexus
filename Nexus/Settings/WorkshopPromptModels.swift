import Foundation
import SwiftData

enum WorkshopPromptKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case systemPrompt
    case chatNamingPrompt
    case nodeNamingPrompt

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .systemPrompt:
            AppLocalization.string("System Prompts", default: "System Prompts")
        case .chatNamingPrompt:
            AppLocalization.string("Chat Naming Prompts", default: "Chat Naming Prompts")
        case .nodeNamingPrompt:
            AppLocalization.string("Node Naming Prompts", default: "Node Naming Prompts")
        }
    }

    var singularDisplayName: String {
        switch self {
        case .systemPrompt:
            AppLocalization.string("System Prompt", default: "System Prompt")
        case .chatNamingPrompt:
            AppLocalization.string("Chat Naming Prompt", default: "Chat Naming Prompt")
        case .nodeNamingPrompt:
            AppLocalization.string("Node Naming Prompt", default: "Node Naming Prompt")
        }
    }

    var workshopPathComponent: String {
        switch self {
        case .systemPrompt:
            "SystemPrompts"
        case .chatNamingPrompt:
            "ChatNamingPrompts"
        case .nodeNamingPrompt:
            "NodeNamingPrompts"
        }
    }

    var currentPromptTitle: String {
        switch self {
        case .systemPrompt:
            AppLocalization.string("Current System Prompt", default: "Current System Prompt")
        case .chatNamingPrompt:
            AppLocalization.string("Current Chat Naming Prompt", default: "Current Chat Naming Prompt")
        case .nodeNamingPrompt:
            AppLocalization.string("Current Node Naming Prompt", default: "Current Node Naming Prompt")
        }
    }

    var defaultPromptText: String {
        switch self {
        case .systemPrompt:
            LocalAgentPlanner.defaultSystemPrompt
        case .chatNamingPrompt:
            ConversationTitleService.defaultChatNamingPrompt
        case .nodeNamingPrompt:
            ConversationNodeNamingService.defaultNodeNamingPrompt
        }
    }
}

@Model
final class WorkshopPromptPackage {
    var id: UUID = UUID()
    var packageIdentifier: String = ""
    var kindRawValue: String = WorkshopPromptKind.systemPrompt.rawValue
    var name: String = ""
    var nickname: String = ""
    var author: String = ""
    var summaryText: String = ""
    var version: String = ""
    var sourceBaseURL: String = ""
    var installSourceRawValue: String = WorkshopPackageInstallSource.workshop.rawValue
    var defaultPromptText: String = ""
    var suggestedTemperature: Double?
    var promptText: String = ""
    var downloadedAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
        id: UUID = UUID(),
        packageIdentifier: String,
        kindRawValue: String,
        name: String,
        nickname: String,
        author: String,
        summaryText: String,
        version: String,
        sourceBaseURL: String,
        installSourceRawValue: String = WorkshopPackageInstallSource.workshop.rawValue,
        defaultPromptText: String,
        suggestedTemperature: Double? = nil,
        promptText: String,
        downloadedAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.packageIdentifier = packageIdentifier
        self.kindRawValue = kindRawValue
        self.name = name
        self.nickname = nickname
        self.author = author
        self.summaryText = summaryText
        self.version = version
        self.sourceBaseURL = sourceBaseURL
        self.installSourceRawValue = installSourceRawValue
        self.defaultPromptText = defaultPromptText
        self.suggestedTemperature = suggestedTemperature
        self.promptText = promptText
        self.downloadedAt = downloadedAt
        self.updatedAt = updatedAt
    }

    var kind: WorkshopPromptKind {
        WorkshopPromptKind(rawValue: kindRawValue) ?? .systemPrompt
    }

    var installSource: WorkshopPackageInstallSource {
        WorkshopPackageInstallSource(rawValue: installSourceRawValue) ?? .workshop
    }

    var hasEdits: Bool {
        defaultPromptText != promptText
    }
}

struct WorkshopPromptListItem: Decodable, Identifiable, Sendable {
    let name: String
    let author: String
    let description: String
    let nickname: String?
    let version: String?

    var id: String { name }
    var displayName: String { (nickname?.isEmpty == false ? nickname : nil) ?? name }
}

struct WorkshopPromptInfo: Sendable {
    let name: String
    let nickname: String
    let author: String
    let version: String
    let shortDescription: String
    let entryPoint: String
    let suggestedTemperature: Double?
}

struct WorkshopPromptDetail: Identifiable, Sendable {
    let kind: WorkshopPromptKind
    let listItem: WorkshopPromptListItem
    let info: WorkshopPromptInfo
    let promptText: String
    let sourceBaseURL: String

    var id: String { packageIdentifier }
    var packageIdentifier: String { WorkshopPromptService.packageIdentifier(for: kind, name: info.name) }
}

enum WorkshopPromptServiceError: LocalizedError {
    case invalidBaseURL
    case invalidResponse
    case httpFailure(Int)
    case invalidInfoPayload
    case invalidPackagePath
    case invalidArchive
    case missingArchiveEntry(String)
    case invalidGitHubRepositoryURL

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            "The workshop base URL is invalid."
        case .invalidResponse:
            "The workshop returned an invalid response."
        case .httpFailure(let statusCode):
            "The workshop request failed with status \(statusCode)."
        case .invalidInfoPayload:
            "The workshop package metadata is invalid."
        case .invalidPackagePath:
            "The workshop package path is invalid."
        case .invalidArchive:
            "The selected file isn't a valid prompt package."
        case .missingArchiveEntry(let path):
            "The prompt package is missing \(path)."
        case .invalidGitHubRepositoryURL:
            "The GitHub repository URL is invalid."
        }
    }
}

struct WorkshopPromptService {
    static let defaultBaseURL = "https://nexus-c1.github.io/nw"

    func fetchCatalog(kind: WorkshopPromptKind, baseURL: String) async throws -> [WorkshopPromptListItem] {
        let url = try catalogURL(kind: kind, baseURL: baseURL)
        let data = try await load(url: url)
        let items = try JSONDecoder().decode([WorkshopPromptListItem].self, from: data)

        return await withTaskGroup(of: (Int, WorkshopPromptListItem).self, returning: [WorkshopPromptListItem].self) { group in
            for (index, item) in items.enumerated() {
                group.addTask {
                    do {
                        let info = try await fetchInfo(kind: kind, name: item.name, baseURL: baseURL)
                        return (
                            index,
                            WorkshopPromptListItem(
                                name: item.name,
                                author: info.author.isEmpty ? item.author : info.author,
                                description: info.shortDescription.isEmpty ? item.description : info.shortDescription,
                                nickname: info.nickname,
                                version: info.version
                            )
                        )
                    } catch {
                        return (index, item)
                    }
                }
            }

            var resolved = items
            for await (index, item) in group {
                resolved[index] = item
            }
            return resolved
        }
    }

    func fetchDetail(kind: WorkshopPromptKind, name: String, baseURL: String) async throws -> WorkshopPromptDetail {
        let resolvedInfo = try await fetchInfo(kind: kind, name: name, baseURL: baseURL)
        let promptURL = try packageURL(kind: kind, name: name, file: resolvedInfo.entryPoint, baseURL: baseURL)
        let resolvedPromptData = try await load(url: promptURL)
        let promptText = String(decoding: resolvedPromptData, as: UTF8.self)
        let listItem = WorkshopPromptListItem(
            name: resolvedInfo.name,
            author: resolvedInfo.author,
            description: resolvedInfo.shortDescription,
            nickname: resolvedInfo.nickname,
            version: resolvedInfo.version
        )

        return WorkshopPromptDetail(
            kind: kind,
            listItem: listItem,
            info: resolvedInfo,
            promptText: promptText,
            sourceBaseURL: normalizedBaseURL(baseURL)
        )
    }

    @MainActor
    func download(
        kind: WorkshopPromptKind,
        name: String,
        baseURL: String,
        modelContext: ModelContext
    ) async throws -> WorkshopPromptPackage {
        let detail = try await fetchDetail(kind: kind, name: name, baseURL: baseURL)
        return try persist(
            detail: detail,
            modelContext: modelContext,
            installSource: .workshop,
            sourceReference: normalizedBaseURL(baseURL)
        )
    }

    @MainActor
    func importPackage(
        kind: WorkshopPromptKind,
        from archiveURL: URL,
        modelContext: ModelContext
    ) throws -> WorkshopPromptPackage {
        let detail = try importedDetail(kind: kind, from: archiveURL)
        return try persist(
            detail: detail,
            modelContext: modelContext,
            installSource: .localArchive,
            sourceReference: archiveURL.absoluteString
        )
    }

    @MainActor
    func installFromGitHub(
        kind: WorkshopPromptKind,
        repositoryURL: String,
        modelContext: ModelContext
    ) async throws -> WorkshopPromptPackage {
        let reference: GitHubRepositoryArchiveReference
        do {
            reference = try GitHubRepositoryArchiveParser().parse(repositoryURL)
        } catch {
            throw WorkshopPromptServiceError.invalidGitHubRepositoryURL
        }

        let archiveData = try await load(url: reference.archiveURL)
        let entries = try readArchiveEntries(from: archiveData)
        let detail = try importedDetail(kind: kind, from: entries, archiveURL: reference.normalizedRepositoryURL)

        return try persist(
            detail: detail,
            modelContext: modelContext,
            installSource: .githubRepository,
            sourceReference: reference.normalizedRepositoryURL.absoluteString
        )
    }

    @MainActor
    func reinstallDefault(package: WorkshopPromptPackage, modelContext: ModelContext) throws {
        package.promptText = package.defaultPromptText
        package.updatedAt = .now
        try syncSelectedPromptIfNeeded(package: package, modelContext: modelContext)
        try modelContext.save()
    }

    @MainActor
    func persist(
        detail: WorkshopPromptDetail,
        modelContext: ModelContext,
        installSource: WorkshopPackageInstallSource = .workshop,
        sourceReference: String? = nil
    ) throws -> WorkshopPromptPackage {
        let identifier = detail.packageIdentifier
        let descriptor = FetchDescriptor<WorkshopPromptPackage>(
            predicate: #Predicate { package in
                package.packageIdentifier == identifier
            }
        )

        let existingPackage = try modelContext.fetch(descriptor).first
        let package = existingPackage ?? WorkshopPromptPackage(
            packageIdentifier: detail.packageIdentifier,
            kindRawValue: detail.kind.rawValue,
            name: detail.info.name,
            nickname: detail.info.nickname,
            author: detail.info.author,
            summaryText: detail.info.shortDescription,
            version: detail.info.version,
            sourceBaseURL: sourceReference ?? detail.sourceBaseURL,
            installSourceRawValue: installSource.rawValue,
            defaultPromptText: detail.promptText,
            suggestedTemperature: detail.info.suggestedTemperature,
            promptText: detail.promptText
        )

        let shouldPreserveEditedText = existingPackage?.hasEdits ?? false
        let resolvedPromptText = shouldPreserveEditedText ? package.promptText : detail.promptText

        package.kindRawValue = detail.kind.rawValue
        package.name = detail.info.name
        package.nickname = detail.info.nickname
        package.author = detail.info.author
        package.summaryText = detail.info.shortDescription
        package.version = detail.info.version
        package.sourceBaseURL = sourceReference ?? detail.sourceBaseURL
        package.installSourceRawValue = installSource.rawValue
        package.defaultPromptText = detail.promptText
        package.suggestedTemperature = detail.info.suggestedTemperature
        package.promptText = resolvedPromptText
        package.downloadedAt = .now
        package.updatedAt = .now

        if package.modelContext == nil {
            modelContext.insert(package)
        }

        try syncSelectedPromptIfNeeded(package: package, modelContext: modelContext)
        try modelContext.save()
        return package
    }

    func catalogURL(kind: WorkshopPromptKind, baseURL: String) throws -> URL {
        try packageURL(kind: kind, name: nil, file: "list.json", baseURL: baseURL)
    }

    func packageURL(kind: WorkshopPromptKind, name: String?, file: String, baseURL: String) throws -> URL {
        guard let rootURL = URL(string: normalizedBaseURL(baseURL)) else {
            throw WorkshopPromptServiceError.invalidBaseURL
        }

        var url = rootURL.appending(path: kind.workshopPathComponent)
        if let name {
            url.append(path: try sanitizedPackageName(name))
        }
        for component in try sanitizedRelativePathComponents(file) {
            url.append(path: component)
        }
        return url
    }

    func normalizedBaseURL(_ baseURL: String) -> String {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = trimmed.isEmpty ? Self.defaultBaseURL : trimmed
        let withScheme = candidate.contains("://") ? candidate : "https://\(candidate)"

        guard var components = URLComponents(string: withScheme),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = components.host,
              host.isEmpty == false else {
            return Self.defaultBaseURL
        }

        components.scheme = scheme
        components.query = nil
        components.fragment = nil
        let normalized = components.url?.absoluteString ?? Self.defaultBaseURL
        return normalized.hasSuffix("/") ? String(normalized.dropLast()) : normalized
    }

    static func packageIdentifier(for kind: WorkshopPromptKind, name: String) -> String {
        "\(kind.rawValue)::\(name)"
    }

    func importedDetail(kind: WorkshopPromptKind, from archiveURL: URL) throws -> WorkshopPromptDetail {
        let archiveData = try readScopedFileData(from: archiveURL)
        let entries = try readArchiveEntries(from: archiveData)
        return try importedDetail(kind: kind, from: entries, archiveURL: archiveURL)
    }

    func fetchInfo(kind: WorkshopPromptKind, name: String, baseURL: String) async throws -> WorkshopPromptInfo {
        let infoURL = try packageURL(kind: kind, name: name, file: "info.plist", baseURL: baseURL)
        let infoData = try await load(url: infoURL)
        return try decodeInfo(from: infoData)
    }

    private func load(url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw WorkshopPromptServiceError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw WorkshopPromptServiceError.httpFailure(httpResponse.statusCode)
        }
        return data
    }

    private func importedDetail(
        kind: WorkshopPromptKind,
        from entries: [SimpleZipArchive.Entry],
        archiveURL: URL
    ) throws -> WorkshopPromptDetail {
        let rootPath = try archiveRootPath(in: entries)
        let infoData = try archiveEntryData(named: "info.plist", within: rootPath, entries: entries)
        let info = try decodeInfo(from: infoData)
        let promptData = try archiveEntryData(named: info.entryPoint, within: rootPath, entries: entries)
        let promptText = String(decoding: promptData, as: UTF8.self)

        return WorkshopPromptDetail(
            kind: kind,
            listItem: .init(
                name: info.name,
                author: info.author,
                description: info.shortDescription,
                nickname: info.nickname,
                version: info.version
            ),
            info: info,
            promptText: promptText,
            sourceBaseURL: archiveURL.absoluteString
        )
    }

    private func readScopedFileData(from url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return try Data(contentsOf: url)
    }

    private func readArchiveEntries(from data: Data) throws -> [SimpleZipArchive.Entry] {
        do {
            return try SimpleZipArchive.readArchive(data: data)
        } catch {
            if error is ChatTransferError {
                throw WorkshopPromptServiceError.invalidArchive
            }
            throw error
        }
    }

    private func archiveRootPath(in entries: [SimpleZipArchive.Entry]) throws -> String {
        let infoEntries = entries.filter { normalizedArchivePath($0.path).hasSuffix("/info.plist") || normalizedArchivePath($0.path) == "info.plist" }
        guard let infoEntry = infoEntries.first else {
            throw WorkshopPromptServiceError.missingArchiveEntry("info.plist")
        }
        guard infoEntries.count == 1 else {
            throw WorkshopPromptServiceError.invalidArchive
        }
        let path = normalizedArchivePath(infoEntry.path)
        guard path.hasSuffix("/info.plist") else {
            return ""
        }
        return String(path.dropLast("/info.plist".count))
    }

    private func archiveEntryData(
        named relativePath: String,
        within rootPath: String,
        entries: [SimpleZipArchive.Entry]
    ) throws -> Data {
        let normalizedRelativePath = try sanitizedRelativePathComponents(relativePath).joined(separator: "/")
        let expectedPath = rootPath.isEmpty ? normalizedRelativePath : "\(rootPath)/\(normalizedRelativePath)"
        guard let entry = entries.first(where: { normalizedArchivePath($0.path) == expectedPath }) else {
            throw WorkshopPromptServiceError.missingArchiveEntry(relativePath)
        }
        return entry.data
    }

    private func normalizedArchivePath(_ path: String) -> String {
        path
            .split(separator: "/", omittingEmptySubsequences: true)
            .joined(separator: "/")
    }

    private func decodeInfo(from data: Data) throws -> WorkshopPromptInfo {
        let payload = try PropertyListSerialization.propertyList(from: data, format: nil)
        guard let dictionary = payload as? [String: Any] else {
            throw WorkshopPromptServiceError.invalidInfoPayload
        }

        let name = dictionary["Name"] as? String ?? ""
        let nickname = dictionary["Nickname"] as? String ?? name
        let author = dictionary["Author"] as? String ?? ""
        let version = dictionary["Version"] as? String ?? ""
        let shortDescription = dictionary["ShortDescription"] as? String ?? ""
        let entryPoint = dictionary["EntryPoint"] as? String ?? "prompt.md"
        let suggestedTemperature = (dictionary["LLMTemperature"] as? NSNumber)?.doubleValue

        guard name.isEmpty == false else {
            throw WorkshopPromptServiceError.invalidInfoPayload
        }

        return WorkshopPromptInfo(
            name: name,
            nickname: nickname,
            author: author,
            version: version,
            shortDescription: shortDescription,
            entryPoint: entryPoint,
            suggestedTemperature: suggestedTemperature
        )
    }

    private func sanitizedPackageName(_ rawValue: String) throws -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false,
              trimmed.contains("/") == false,
              trimmed.contains("\\") == false,
              trimmed != ".",
              trimmed != ".." else {
            throw WorkshopPromptServiceError.invalidPackagePath
        }
        return trimmed
    }

    private func sanitizedRelativePathComponents(_ rawValue: String) throws -> [String] {
        let components = rawValue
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
            throw WorkshopPromptServiceError.invalidPackagePath
        }
        return components
    }

    @MainActor
    private func syncSelectedPromptIfNeeded(
        package: WorkshopPromptPackage,
        modelContext: ModelContext
    ) throws {
        let settingsRecords = try modelContext.fetch(FetchDescriptor<ModelServiceSettings>())
        guard let settings = settingsRecords.first(where: { $0.singletonID == ModelServiceSettings.defaultSingletonID }) ?? settingsRecords.first,
              PromptPackageSelectionSupport.selectedPackageIdentifier(kind: package.kind, settings: settings) == package.packageIdentifier else {
            return
        }

        PromptPackageSelectionSupport.assignPromptText(package.promptText, kind: package.kind, settings: settings)
        settings.updatedAt = .now
    }
}
