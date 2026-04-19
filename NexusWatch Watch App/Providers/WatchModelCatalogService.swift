import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

struct WatchModelCatalogService {
    func fetchModelIdentifiers(for settings: ModelServiceSettings) async throws -> [String] {
        let baseURL: String
        let apiKey: String?
        switch settings.activeSource {
        case .openAICompatibleHTTP:
            baseURL = settings.openAIBaseURL
            apiKey = settings.openAIAPIKey
        case .localModelServer:
            baseURL = settings.externalLocalEndpoint
            apiKey = nil
        default:
            return []
        }

        guard let endpoint = OpenAICompatibleEndpointResolver.modelsURL(baseURL: baseURL) else {
            throw WatchConversationDataError.invalidBaseURL(baseURL)
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.timeoutInterval = 30
        if let apiKey, apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw WatchConversationDataError.invalidHTTPResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let preview = String(decoding: data.prefix(240), as: UTF8.self)
            throw WatchConversationDataError.httpFailure(httpResponse.statusCode, preview)
        }

        let payload = try JSONDecoder().decode(CompatibleModelCatalogResponse.self, from: data)
        return payload.data.map(\.id).sorted()
    }
}

struct OpenAICompatibleEndpointResolver {
    static func modelsURL(baseURL: String) -> URL? {
        resolve(baseURL: baseURL, terminalPath: "models")
    }

    static func chatCompletionsURL(baseURL: String) -> URL? {
        resolve(baseURL: baseURL, terminalPath: "chat/completions")
    }

    private static func resolve(baseURL: String, terminalPath: String) -> URL? {
        let normalized = normalizedBaseURL(baseURL)
        guard let url = URL(string: normalized) else {
            return nil
        }

        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.hasSuffix(terminalPath) {
            return url
        }
        if path.hasSuffix("models") {
            return replacingLastPathComponent(of: url, with: terminalPath)
        }
        if path.hasSuffix("chat/completions") {
            return replacingPathSuffix(of: url, suffix: "chat/completions", replacement: terminalPath)
        }
        if path.hasSuffix("v1") {
            return url.appending(path: terminalPath)
        }
        return url.appending(path: terminalPath)
    }

    private static func replacingLastPathComponent(of url: URL, with component: String) -> URL? {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let basePath = url.deletingLastPathComponent().path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components?.path = "/" + [basePath, component].filter { $0.isEmpty == false }.joined(separator: "/")
        return components?.url
    }

    private static func replacingPathSuffix(of url: URL, suffix: String, replacement: String) -> URL? {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let trimmedPath = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard trimmedPath.hasSuffix(suffix) else {
            return nil
        }
        let basePath = String(trimmedPath.dropLast(suffix.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components?.path = "/" + [basePath, replacement].filter { $0.isEmpty == false }.joined(separator: "/")
        return components?.url
    }

    private static func normalizedBaseURL(_ rawValue: String) -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false,
              var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = components.host,
              host.isEmpty == false else {
            return ""
        }

        components.scheme = scheme
        components.query = nil
        components.fragment = nil
        let normalized = components.url?.absoluteString ?? trimmed
        return normalized.hasSuffix("/") ? String(normalized.dropLast()) : normalized
    }
}

struct CompatibleModelCatalogResponse: Decodable {
    let data: [CompatibleModelCatalogEntry]
}

struct CompatibleModelCatalogEntry: Decodable {
    let id: String
}

#if canImport(FoundationModels)
enum WatchFoundationModelAvailability {
    static var statusText: String {
        switch SystemLanguageModel.default.availability {
        case .available:
            "Available on this device."
        case .unavailable(.deviceNotEligible):
            "This device is not eligible for Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled):
            "Apple Intelligence is turned off."
        case .unavailable(.modelNotReady):
            "The on-device model is still downloading or preparing."
        case .unavailable(let other):
            String(describing: other)
        }
    }
}
#else
enum WatchFoundationModelAvailability {
    static let statusText = "This build does not include the Foundation Models framework."
}
#endif
