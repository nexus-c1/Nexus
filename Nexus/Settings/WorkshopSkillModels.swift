import Foundation
import SwiftData

@Model
final class WorkshopSkillPackage {
    var id: UUID = UUID()
    var packageIdentifier: String = ""
    var name: String = ""
    var nickname: String = ""
    var author: String = ""
    var summaryText: String = ""
    var version: String = ""
    var sourceBaseURL: String = ""
    var installSourceRawValue: String = WorkshopPackageInstallSource.workshop.rawValue
    var defaultSkillText: String = ""
    var skillText: String = ""
    var enabled: Bool = true
    var downloadedAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
        id: UUID = UUID(),
        packageIdentifier: String,
        name: String,
        nickname: String,
        author: String,
        summaryText: String,
        version: String,
        sourceBaseURL: String,
        installSourceRawValue: String = WorkshopPackageInstallSource.workshop.rawValue,
        defaultSkillText: String,
        skillText: String,
        enabled: Bool = true,
        downloadedAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.packageIdentifier = packageIdentifier
        self.name = name
        self.nickname = nickname
        self.author = author
        self.summaryText = summaryText
        self.version = version
        self.sourceBaseURL = sourceBaseURL
        self.installSourceRawValue = installSourceRawValue
        self.defaultSkillText = defaultSkillText
        self.skillText = skillText
        self.enabled = enabled
        self.downloadedAt = downloadedAt
        self.updatedAt = updatedAt
    }

    var installSource: WorkshopPackageInstallSource {
        WorkshopPackageInstallSource(rawValue: installSourceRawValue) ?? .workshop
    }

    var hasEdits: Bool {
        defaultSkillText != skillText
    }
}

struct WorkshopSkillListItem: Decodable, Identifiable, Sendable {
    let name: String
    let author: String
    let description: String
    let nickname: String?
    let version: String?

    var id: String { name }
    var displayName: String { (nickname?.isEmpty == false ? nickname : nil) ?? name }
}

struct WorkshopSkillInfo: Sendable {
    let name: String
    let nickname: String
    let author: String
    let version: String
    let shortDescription: String
    let entryPoint: String
}

struct WorkshopSkillDetail: Identifiable, Sendable {
    let listItem: WorkshopSkillListItem
    let info: WorkshopSkillInfo
    let skillText: String
    let sourceBaseURL: String

    var id: String { packageIdentifier }
    var packageIdentifier: String { WorkshopSkillService.packageIdentifier(for: info.name) }
}

enum WorkshopSkillServiceError: LocalizedError {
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
            "The workshop URL is invalid."
        case .invalidResponse:
            "The workshop returned an invalid response."
        case .httpFailure(let statusCode):
            "The workshop request failed with status \(statusCode)."
        case .invalidInfoPayload:
            "The skill package metadata is invalid."
        case .invalidPackagePath:
            "The skill package path is invalid."
        case .invalidArchive:
            "The selected file isn't a valid skill package."
        case .missingArchiveEntry(let path):
            "The skill package is missing \(path)."
        case .invalidGitHubRepositoryURL:
            "The GitHub repository URL is invalid."
        }
    }
}

struct WorkshopSkillService {
    func fetchCatalog(baseURL: String) async throws -> [WorkshopSkillListItem] {
        let url = try catalogURL(baseURL: baseURL)
        let data = try await load(url: url)
        let items = try JSONDecoder().decode([WorkshopSkillListItem].self, from: data)

        return await withTaskGroup(of: (Int, WorkshopSkillListItem).self, returning: [WorkshopSkillListItem].self) { group in
            for (index, item) in items.enumerated() {
                group.addTask {
                    do {
                        let info = try await fetchInfo(name: item.name, baseURL: baseURL)
                        return (
                            index,
                            WorkshopSkillListItem(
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

    func fetchDetail(name: String, baseURL: String) async throws -> WorkshopSkillDetail {
        let resolvedInfo = try await fetchInfo(name: name, baseURL: baseURL)
        let skillURL = try packageURL(name: name, file: resolvedInfo.entryPoint, baseURL: baseURL)
        let resolvedSkillData = try await load(url: skillURL)
        let skillText = String(decoding: resolvedSkillData, as: UTF8.self)

        return WorkshopSkillDetail(
            listItem: .init(
                name: resolvedInfo.name,
                author: resolvedInfo.author,
                description: resolvedInfo.shortDescription,
                nickname: resolvedInfo.nickname,
                version: resolvedInfo.version
            ),
            info: resolvedInfo,
            skillText: skillText,
            sourceBaseURL: normalizedBaseURL(baseURL)
        )
    }

    @MainActor
    func download(name: String, baseURL: String, modelContext: ModelContext) async throws -> WorkshopSkillPackage {
        let detail = try await fetchDetail(name: name, baseURL: baseURL)
        return try persist(
            detail: detail,
            modelContext: modelContext,
            installSource: .workshop,
            sourceReference: normalizedBaseURL(baseURL)
        )
    }

    @MainActor
    func importPackage(from archiveURL: URL, modelContext: ModelContext) throws -> WorkshopSkillPackage {
        let detail = try importedDetail(from: archiveURL)
        return try persist(
            detail: detail,
            modelContext: modelContext,
            installSource: .localArchive,
            sourceReference: archiveURL.absoluteString
        )
    }

    @MainActor
    func installFromGitHub(repositoryURL: String, modelContext: ModelContext) async throws -> WorkshopSkillPackage {
        let reference: GitHubRepositoryArchiveReference
        do {
            reference = try GitHubRepositoryArchiveParser().parse(repositoryURL)
        } catch {
            throw WorkshopSkillServiceError.invalidGitHubRepositoryURL
        }

        let archiveData = try await load(url: reference.archiveURL)
        let entries = try readArchiveEntries(from: archiveData)
        let detail = try importedDetail(from: entries, archiveURL: reference.normalizedRepositoryURL)

        return try persist(
            detail: detail,
            modelContext: modelContext,
            installSource: .githubRepository,
            sourceReference: reference.normalizedRepositoryURL.absoluteString
        )
    }

    @MainActor
    func reinstallDefault(package: WorkshopSkillPackage, modelContext: ModelContext) throws {
        package.skillText = package.defaultSkillText
        package.updatedAt = .now
        try modelContext.save()
    }

    @MainActor
    func persist(
        detail: WorkshopSkillDetail,
        modelContext: ModelContext,
        installSource: WorkshopPackageInstallSource = .workshop,
        sourceReference: String? = nil
    ) throws -> WorkshopSkillPackage {
        let identifier = detail.packageIdentifier
        let descriptor = FetchDescriptor<WorkshopSkillPackage>(
            predicate: #Predicate { package in
                package.packageIdentifier == identifier
            }
        )

        let existingPackage = try modelContext.fetch(descriptor).first
        let package = existingPackage ?? WorkshopSkillPackage(
            packageIdentifier: identifier,
            name: detail.info.name,
            nickname: detail.info.nickname,
            author: detail.info.author,
            summaryText: detail.info.shortDescription,
            version: detail.info.version,
            sourceBaseURL: sourceReference ?? detail.sourceBaseURL,
            installSourceRawValue: installSource.rawValue,
            defaultSkillText: detail.skillText,
            skillText: detail.skillText,
            enabled: true
        )

        let shouldPreserveEditedText = existingPackage?.hasEdits ?? false
        let resolvedSkillText = shouldPreserveEditedText ? package.skillText : detail.skillText
        let resolvedEnabledState = existingPackage?.enabled ?? true

        package.name = detail.info.name
        package.nickname = detail.info.nickname
        package.author = detail.info.author
        package.summaryText = detail.info.shortDescription
        package.version = detail.info.version
        package.sourceBaseURL = sourceReference ?? detail.sourceBaseURL
        package.installSourceRawValue = installSource.rawValue
        package.defaultSkillText = detail.skillText
        package.skillText = resolvedSkillText
        package.enabled = resolvedEnabledState
        package.downloadedAt = .now
        package.updatedAt = .now

        if package.modelContext == nil {
            modelContext.insert(package)
        }

        try modelContext.save()
        return package
    }

    func catalogURL(baseURL: String) throws -> URL {
        try packageURL(name: nil, file: "list.json", baseURL: baseURL)
    }

    func packageURL(name: String?, file: String, baseURL: String) throws -> URL {
        guard let rootURL = URL(string: normalizedBaseURL(baseURL)) else {
            throw WorkshopSkillServiceError.invalidBaseURL
        }

        var url = rootURL.appending(path: "Skills")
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
        let candidate = trimmed.isEmpty ? WorkshopPromptService.defaultBaseURL : trimmed
        let withScheme = candidate.contains("://") ? candidate : "https://\(candidate)"

        guard var components = URLComponents(string: withScheme),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = components.host,
              host.isEmpty == false else {
            return WorkshopPromptService.defaultBaseURL
        }

        components.scheme = scheme
        components.query = nil
        components.fragment = nil
        let normalized = components.url?.absoluteString ?? WorkshopPromptService.defaultBaseURL
        return normalized.hasSuffix("/") ? String(normalized.dropLast()) : normalized
    }

    static func packageIdentifier(for name: String) -> String {
        "skill::\(name)"
    }

    func importedDetail(from archiveURL: URL) throws -> WorkshopSkillDetail {
        let archiveData = try readScopedFileData(from: archiveURL)
        let entries = try readArchiveEntries(from: archiveData)
        return try importedDetail(from: entries, archiveURL: archiveURL)
    }

    func fetchInfo(name: String, baseURL: String) async throws -> WorkshopSkillInfo {
        let infoURL = try packageURL(name: name, file: "info.plist", baseURL: baseURL)
        let infoData = try await load(url: infoURL)
        return try decodeInfo(from: infoData)
    }

    private func load(url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw WorkshopSkillServiceError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw WorkshopSkillServiceError.httpFailure(httpResponse.statusCode)
        }
        return data
    }

    private func importedDetail(from entries: [SimpleZipArchive.Entry], archiveURL: URL) throws -> WorkshopSkillDetail {
        let rootPath = try archiveRootPath(in: entries)
        let infoData = try archiveEntryData(named: "info.plist", within: rootPath, entries: entries)
        let info = try decodeInfo(from: infoData)
        let entryPoint = try archiveEntryData(named: info.entryPoint, within: rootPath, entries: entries)
        let skillText = String(decoding: entryPoint, as: UTF8.self)

        return WorkshopSkillDetail(
            listItem: .init(
                name: info.name,
                author: info.author,
                description: info.shortDescription,
                nickname: info.nickname,
                version: info.version
            ),
            info: info,
            skillText: skillText,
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
                throw WorkshopSkillServiceError.invalidArchive
            }
            throw error
        }
    }

    private func archiveRootPath(in entries: [SimpleZipArchive.Entry]) throws -> String {
        let infoEntries = entries.filter { normalizedArchivePath($0.path).hasSuffix("/info.plist") || normalizedArchivePath($0.path) == "info.plist" }
        guard let infoEntry = infoEntries.first else {
            throw WorkshopSkillServiceError.missingArchiveEntry("info.plist")
        }
        guard infoEntries.count == 1 else {
            throw WorkshopSkillServiceError.invalidArchive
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
            throw WorkshopSkillServiceError.missingArchiveEntry(relativePath)
        }
        return entry.data
    }

    private func normalizedArchivePath(_ path: String) -> String {
        path
            .split(separator: "/", omittingEmptySubsequences: true)
            .joined(separator: "/")
    }

    private func decodeInfo(from data: Data) throws -> WorkshopSkillInfo {
        let payload = try PropertyListSerialization.propertyList(from: data, format: nil)
        guard let dictionary = payload as? [String: Any] else {
            throw WorkshopSkillServiceError.invalidInfoPayload
        }

        let name = dictionary["Name"] as? String ?? ""
        let nickname = dictionary["Nickname"] as? String ?? name
        let author = dictionary["Author"] as? String ?? ""
        let version = dictionary["Version"] as? String ?? ""
        let shortDescription = dictionary["ShortDescription"] as? String ?? ""
        let entryPoint = dictionary["EntryPoint"] as? String ?? "skill.md"

        guard name.isEmpty == false else {
            throw WorkshopSkillServiceError.invalidInfoPayload
        }

        return WorkshopSkillInfo(
            name: name,
            nickname: nickname,
            author: author,
            version: version,
            shortDescription: shortDescription,
            entryPoint: entryPoint
        )
    }

    private func sanitizedPackageName(_ rawValue: String) throws -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false,
              trimmed.contains("/") == false,
              trimmed.contains("\\") == false,
              trimmed != ".",
              trimmed != ".." else {
            throw WorkshopSkillServiceError.invalidPackagePath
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
            throw WorkshopSkillServiceError.invalidPackagePath
        }
        return components
    }
}
