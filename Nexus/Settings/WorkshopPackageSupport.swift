import Foundation

enum WorkshopPackageInstallSource: String, Codable, CaseIterable, Sendable {
    case workshop
    case githubRepository
    case localArchive

    var displayName: String {
        switch self {
        case .workshop:
            AppLocalization.string("Workshop", default: "Workshop")
        case .githubRepository:
            AppLocalization.string("GitHub Repository", default: "GitHub Repository")
        case .localArchive:
            AppLocalization.string("Imported ZIP", default: "Imported ZIP")
        }
    }
}

struct SkillWorkshopRoute: Hashable, Codable, Identifiable {
    let packageName: String

    var id: String { packageName }
}

struct PromptWorkshopRoute: Hashable, Codable, Identifiable {
    let kindRawValue: String
    let packageName: String

    var id: String { "\(kindRawValue)::\(packageName)" }

    var kind: WorkshopPromptKind? {
        WorkshopPromptKind(rawValue: kindRawValue)
    }
}

struct GitHubRepositoryArchiveReference: Sendable {
    let owner: String
    let repository: String
    let ref: String?

    var normalizedRepositoryURL: URL {
        var url = URL(string: "https://github.com")!
        url.append(path: owner)
        url.append(path: repository)
        if let ref, ref.isEmpty == false {
            url.append(path: "tree")
            for component in ref.split(separator: "/", omittingEmptySubsequences: true) {
                url.append(path: String(component))
            }
        }
        return url
    }

    var archiveURL: URL {
        var url = URL(string: "https://api.github.com/repos/\(owner)/\(repository)/zipball")!
        if let ref, ref.isEmpty == false {
            url.append(path: ref)
        }
        return url
    }
}

enum GitHubRepositoryArchiveError: LocalizedError {
    case invalidRepositoryURL

    var errorDescription: String? {
        switch self {
        case .invalidRepositoryURL:
            "The GitHub repository URL is invalid."
        }
    }
}

struct GitHubRepositoryArchiveParser {
    func parse(_ rawValue: String) throws -> GitHubRepositoryArchiveReference {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else {
            throw GitHubRepositoryArchiveError.invalidRepositoryURL
        }

        let withScheme = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let components = URLComponents(string: withScheme),
              let host = components.host?.lowercased(),
              host == "github.com" || host == "www.github.com" else {
            throw GitHubRepositoryArchiveError.invalidRepositoryURL
        }

        let pathComponents = components.path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)

        guard pathComponents.count >= 2 else {
            throw GitHubRepositoryArchiveError.invalidRepositoryURL
        }

        let owner = pathComponents[0]
        let repository = normalizedRepositoryName(pathComponents[1])
        guard owner.isEmpty == false, repository.isEmpty == false else {
            throw GitHubRepositoryArchiveError.invalidRepositoryURL
        }

        let ref: String?
        switch pathComponents.count {
        case 2:
            ref = nil
        default:
            guard pathComponents.count >= 4, pathComponents[2] == "tree" else {
                throw GitHubRepositoryArchiveError.invalidRepositoryURL
            }
            let joinedRef = pathComponents.dropFirst(3).joined(separator: "/")
            guard joinedRef.isEmpty == false else {
                throw GitHubRepositoryArchiveError.invalidRepositoryURL
            }
            ref = joinedRef
        }

        return GitHubRepositoryArchiveReference(
            owner: owner,
            repository: repository,
            ref: ref
        )
    }

    private func normalizedRepositoryName(_ rawValue: String) -> String {
        rawValue.hasSuffix(".git") ? String(rawValue.dropLast(4)) : rawValue
    }
}

enum PromptPackageSelectionSupport {
    static func selectedPackageIdentifier(
        kind: WorkshopPromptKind,
        settings: ModelServiceSettings
    ) -> String? {
        switch kind {
        case .systemPrompt:
            settings.selectedSystemPromptPackageIdentifier
        case .chatNamingPrompt:
            settings.selectedChatNamingPromptPackageIdentifier
        case .nodeNamingPrompt:
            settings.selectedNodeNamingPromptPackageIdentifier
        }
    }

    static func assignPromptText(
        _ promptText: String?,
        kind: WorkshopPromptKind,
        settings: ModelServiceSettings
    ) {
        switch kind {
        case .systemPrompt:
            settings.customSystemPrompt = promptText
        case .chatNamingPrompt:
            settings.customChatNamingPrompt = promptText
        case .nodeNamingPrompt:
            settings.customNodeNamingPrompt = promptText
        }
    }

    static func setSelectedPackageIdentifier(
        _ identifier: String?,
        kind: WorkshopPromptKind,
        settings: ModelServiceSettings
    ) {
        switch kind {
        case .systemPrompt:
            settings.selectedSystemPromptPackageIdentifier = identifier
        case .chatNamingPrompt:
            settings.selectedChatNamingPromptPackageIdentifier = identifier
        case .nodeNamingPrompt:
            settings.selectedNodeNamingPromptPackageIdentifier = identifier
        }
    }
}
