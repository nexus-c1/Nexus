import Foundation
import SwiftData
#if canImport(FoundationModels)
import FoundationModels
#endif

struct ModelProviderDescriptor: Sendable {
    let source: ModelServiceSource
    let providerLabel: String
    let modelIdentifier: String
    let baseURL: String?
    let apiKey: String?
    let visionEnabled: Bool
}

struct ModelGenerationRequest: Sendable {
    let normalizedInput: String
    let systemPrompt: String
    let contextBlocks: [ModelPromptContextBlock]
    let transcript: [ProjectedTurn]
    let temperature: Double
    let imageParts: [OpenAIAgentImagePart]

    var additionalSystemMessages: [String] {
        contextBlocks.map(\.renderedMessage)
    }

    init(
        normalizedInput: String,
        systemPrompt: String,
        contextBlocks: [ModelPromptContextBlock] = [],
        transcript: [ProjectedTurn],
        temperature: Double = 0.3,
        imageParts: [OpenAIAgentImagePart] = []
    ) {
        self.normalizedInput = normalizedInput
        self.systemPrompt = systemPrompt
        self.contextBlocks = contextBlocks
        self.transcript = transcript
        self.temperature = temperature
        self.imageParts = imageParts
    }
}

struct ModelGenerationResult: Sendable {
    let text: String
    let providerLabel: String
    let modelIdentifier: String
    let tokenCountInput: Int?
    let tokenCountOutput: Int?
}

struct ModelGenerationChunk: Sendable {
    let textDelta: String
    let accumulatedText: String
    let reasoningDelta: String?
    let accumulatedReasoning: String?
}

enum ProviderConnectivityVerifier {
    static func verify(
        source: ModelServiceSource,
        baseURL: String,
        apiKey: String?,
        modelIdentifier: String
    ) async throws {
        let normalizedBaseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedModelIdentifier = modelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)

        guard normalizedModelIdentifier.isEmpty == false else {
            throw ModelServiceError.missingModelIdentifier
        }
        if source == .onDeviceModels {
            try await OnDeviceModelService.shared.verifyAvailability(
                modelIdentifier: normalizedModelIdentifier,
                modelFilePath: normalizedBaseURL
            )
            return
        }
        guard normalizedBaseURL.isEmpty == false else {
            throw ModelServiceError.invalidBaseURL(baseURL)
        }
        if source == .localModelServer {
            try await LocalModelServerService.shared.verifyAvailability(
                executableHint: normalizedBaseURL,
                modelIdentifier: normalizedModelIdentifier
            )
            return
        }
        if source == .openAICompatibleHTTP, (apiKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ModelServiceError.missingAPIKey
        }

        guard let endpoint = OpenAICompatibleEndpointResolver.chatCompletionsURL(baseURL: normalizedBaseURL) else {
            throw ModelServiceError.invalidBaseURL(baseURL)
        }

        let payload = CompatibleChatCompletionsRequest(
            model: normalizedModelIdentifier,
            messages: [CompatibleChatMessage(role: "user", content: "ping")],
            temperature: 0,
            maxTokens: 1,
            stream: false
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 30
        if let apiKey, apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ModelServiceError.invalidHTTPResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let preview = String(decoding: data.prefix(240), as: UTF8.self)
            throw ModelServiceError.httpFailure(httpResponse.statusCode, preview)
        }
    }
}

enum ModelServiceError: LocalizedError {
    case missingSettings
    case missingAPIKey
    case missingModelIdentifier
    case missingLocalModelFile(String)
    case unsupportedSource(ModelServiceSource)
    case unsupportedFoundationModel(String)
    case foundationModelUnavailable(String)
    case localRuntimeUnavailableInBuild
    case localRuntimeFailedToInitialize
    case unsupportedOpenAIModel(String)
    case emptyResponse
    case emptyModelCatalog
    case invalidBaseURL(String)
    case invalidHTTPResponse
    case httpFailure(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingSettings:
            AppLocalization.string(
                "No model settings were found. Open Settings to configure a provider.",
                default: "No model settings were found. Open Settings to configure a provider."
            )
        case .missingAPIKey:
            AppLocalization.string(
                "The OpenAI API key is missing. Open Settings to add it.",
                default: "The OpenAI API key is missing. Open Settings to add it."
            )
        case .missingModelIdentifier:
            AppLocalization.string(
                "No model is selected. Open Settings to choose a model.",
                default: "No model is selected. Open Settings to choose a model."
            )
        case .missingLocalModelFile(let identifier):
            AppLocalization.format(
                "The local model file for \"%@\" is missing or unavailable.",
                default: "The local model file for \"%@\" is missing or unavailable.",
                identifier
            )
        case .unsupportedSource(let source):
            AppLocalization.format("%@ is not implemented yet.", default: "%@ is not implemented yet.", source.displayName)
        case .unsupportedFoundationModel(let modelIdentifier):
            AppLocalization.format(
                "The configured Foundation Models identifier is not supported by this build: %@",
                default: "The configured Foundation Models identifier is not supported by this build: %@",
                modelIdentifier
            )
        case .foundationModelUnavailable(let reason):
            AppLocalization.format(
                "Foundation Models is unavailable on this device: %@",
                default: "Foundation Models is unavailable on this device: %@",
                reason
            )
        case .localRuntimeUnavailableInBuild:
            AppLocalization.string(
                "This build does not include the On-Device Models engine.",
                default: "This build does not include the On-Device Models engine."
            )
        case .localRuntimeFailedToInitialize:
            AppLocalization.string(
                "On-Device Models could not initialize the selected model.",
                default: "On-Device Models could not initialize the selected model."
            )
        case .unsupportedOpenAIModel(let modelIdentifier):
            AppLocalization.format(
                "The configured OpenAI model is not supported by the current SwiftOpenAI adapter: %@",
                default: "The configured OpenAI model is not supported by the current SwiftOpenAI adapter: %@",
                modelIdentifier
            )
        case .emptyResponse:
            AppLocalization.string("The model returned an empty response.", default: "The model returned an empty response.")
        case .emptyModelCatalog:
            AppLocalization.string("The provider returned an empty model catalog.", default: "The provider returned an empty model catalog.")
        case .invalidBaseURL(let baseURL):
            AppLocalization.format("The configured base URL is invalid: %@", default: "The configured base URL is invalid: %@", baseURL)
        case .invalidHTTPResponse:
            AppLocalization.string("The provider returned a non-HTTP response.", default: "The provider returned a non-HTTP response.")
        case .httpFailure(let statusCode, let preview):
            AppLocalization.format(
                "The provider request failed with status %lld. %@",
                default: "The provider request failed with status %lld. %@",
                statusCode,
                preview
            )
        }
    }
}

protocol AIModelCallingService {
    func supportedSources() -> [ModelServiceSource]
    func activeProviderDescriptor() throws -> ModelProviderDescriptor
    func generate(using descriptor: ModelProviderDescriptor, request: ModelGenerationRequest) async throws -> ModelGenerationResult
    func streamGenerate(
        using descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error>
}

enum FoundationModelAvailability {
    #if canImport(FoundationModels)
    static func describe(_ availability: SystemLanguageModel.Availability) -> String {
        switch availability {
        case .available:
            AppLocalization.string("Available", default: "Available")
        case .unavailable(.deviceNotEligible):
            AppLocalization.string("This device is not eligible for Apple Intelligence.", default: "This device is not eligible for Apple Intelligence.")
        case .unavailable(.appleIntelligenceNotEnabled):
            AppLocalization.string("Apple Intelligence is turned off in Settings.", default: "Apple Intelligence is turned off in Settings.")
        case .unavailable(.modelNotReady):
            AppLocalization.string("The on-device model is still downloading or preparing.", default: "The on-device model is still downloading or preparing.")
        case .unavailable(let other):
            String(describing: other)
        }
    }
    #else
    static func describeUnavailableInBuild() -> String {
        AppLocalization.string("This build does not include the Foundation Models framework.", default: "This build does not include the Foundation Models framework.")
    }
    #endif
}

struct ModelServiceSettingsRepository {
    let modelContext: ModelContext

    func loadOrCreateSettings() throws -> ModelServiceSettings {
        let singletonID = ModelServiceSettings.defaultSingletonID
        let descriptor = FetchDescriptor<ModelServiceSettings>(
            predicate: #Predicate { $0.singletonID == singletonID }
        )

        let matches = try modelContext.fetch(descriptor)
        if let settings = matches.max(by: { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt {
                return lhs.updatedAt < rhs.updatedAt
            }
            return lhs.createdAt < rhs.createdAt
        }) {
            for duplicate in matches where duplicate.id != settings.id {
                modelContext.delete(duplicate)
            }
            if matches.count > 1 {
                try modelContext.save()
            }
            materializeToolDefaults(settings)
            return settings
        }

        let settings = ModelServiceSettings()
        modelContext.insert(settings)
        materializeToolDefaults(settings)
        try modelContext.save()
        return settings
    }

    /// Ensures optional Bool tool flags are explicitly set to their intended
    /// defaults so that SwiftData persists them.  Without this, nil values
    /// fall back to in-memory defaults that are lost on relaunch.
    private func materializeToolDefaults(_ settings: ModelServiceSettings) {
        var didChange = false
        func ensure(_ keyPath: ReferenceWritableKeyPath<ModelServiceSettings, Bool?>, _ defaultValue: Bool) {
            if settings[keyPath: keyPath] == nil {
                settings[keyPath: keyPath] = defaultValue
                didChange = true
            }
        }
        ensure(\.toolsEnabled, true)
        ensure(\.currentDateTimeToolEnabled, true)
        ensure(\.currentLocationToolEnabled, false)
        ensure(\.deviceStatusToolEnabled, false)
        ensure(\.memoryToolEnabled, false)
        ensure(\.projectContextToolEnabled, true)
        ensure(\.workspaceBrowserToolEnabled, false)
        ensure(\.workspaceFileLinkToolEnabled, false)
        ensure(\.renderMarkdownPDFToolEnabled, false)
        ensure(\.searchConversationToolEnabled, false)
        ensure(\.conversationContextToolEnabled, true)
        ensure(\.renameConversationTitleToolEnabled, true)
        ensure(\.webRequestToolEnabled, false)
        ensure(\.localShellRuntimeToolEnabled, false)
        ensure(\.appleRemindersToolEnabled, false)
        ensure(\.appleCalendarToolEnabled, false)
        ensure(\.appleWalletToolEnabled, false)
        ensure(\.divingFishMaimaiToolEnabled, false)
        ensure(\.listDirectoryToolEnabled, false)
        ensure(\.findFilesToolEnabled, false)
        ensure(\.findTextInFilesToolEnabled, false)
        ensure(\.readFileToolEnabled, false)
        ensure(\.createFolderToolEnabled, false)
        ensure(\.createFileToolEnabled, false)
        ensure(\.editFileToolEnabled, false)
        ensure(\.replaceStringToolEnabled, false)
        ensure(\.applyPatchToolEnabled, false)
        ensure(\.visionEnabled, false)
        ensure(\.markdownPDFPageNumberEnabled, true)
        ensure(\.markdownPDFPageBorderEnabled, true)
        if didChange {
            try? modelContext.save()
        }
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
        components?.path = "/" + [basePath, component]
            .filter { !$0.isEmpty }
            .joined(separator: "/")
        return components?.url
    }

    private static func replacingPathSuffix(of url: URL, suffix: String, replacement: String) -> URL? {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let trimmedPath = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard trimmedPath.hasSuffix(suffix) else {
            return nil
        }
        let basePath = String(trimmedPath.dropLast(suffix.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components?.path = "/" + [basePath, replacement]
            .filter { !$0.isEmpty }
            .joined(separator: "/")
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

struct CompatibleChatCompletionsRequest: Encodable {
    let model: String
    let messages: [CompatibleChatMessage]
    let temperature: Double
    let maxTokens: Int
    let stream: Bool

    private enum CodingKeys: String, CodingKey {
        case model
        case messages
        case temperature
        case maxTokens = "max_tokens"
        case stream
    }
}

struct CompatibleChatMessage: Encodable {
    let role: String
    let content: String
    let imageParts: [OpenAIAgentImagePart]?

    init(role: String, content: String, imageParts: [OpenAIAgentImagePart]? = nil) {
        self.role = role
        self.content = content
        self.imageParts = imageParts
    }

    private enum CodingKeys: String, CodingKey {
        case role
        case content
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(role, forKey: .role)
        if let imageParts, !imageParts.isEmpty {
            var parts: [OpenAIAgentContentPart] = [.text(content)]
            parts.append(contentsOf: imageParts.map { .imageURL($0.dataURL) })
            try container.encode(parts, forKey: .content)
        } else {
            try container.encode(content, forKey: .content)
        }
    }
}

struct CompatibleChatCompletionsStreamResponse: Decodable {
    let choices: [CompatibleChatStreamChoice]
}

struct CompatibleChatStreamChoice: Decodable {
    let delta: CompatibleChatStreamDelta?
}

struct CompatibleChatStreamDelta: Decodable {
    let content: String?
    let reasoningContent: String?

    private enum CodingKeys: String, CodingKey {
        case content
        case reasoningContent = "reasoning_content"
    }
}
