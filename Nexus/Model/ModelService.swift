import Foundation
import OSLog
import SwiftData
import SwiftOpenAI
#if canImport(FoundationModels)
import FoundationModels
#endif

struct UniversalAIModelService: AIModelCallingService {
    let modelContext: ModelContext

    func supportedSources() -> [ModelServiceSource] {
        [
            .foundationModels,
            .onDeviceModels,
            .localModelServer,
            .openAICompatibleHTTP,
        ]
    }

    func activeProviderDescriptor() throws -> ModelProviderDescriptor {
        let settings = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        let vision = settings.visionEnabled ?? false

        switch settings.activeSource {
        case .foundationModels:
            return ModelProviderDescriptor(
                source: .foundationModels,
                providerLabel: ModelServiceSource.foundationModels.providerLabel,
                modelIdentifier: settings.foundationModelIdentifier,
                baseURL: nil,
                apiKey: nil,
                visionEnabled: vision
            )
        case .onDeviceModels:
            let modelIdentifier = settings.appleManagedLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard modelIdentifier.isEmpty == false else {
                throw ModelServiceError.missingModelIdentifier
            }
            LocalRuntimeLibraryService.repairMissingLocalFileReferences(modelContext: modelContext)
            let descriptor = FetchDescriptor<LocalRuntimeModelAsset>()
            let modelAsset = try modelContext.fetch(descriptor).first {
                $0.runtimeModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
                    .caseInsensitiveCompare(modelIdentifier) == .orderedSame
            }
            let localFilePath = modelAsset?.localFilePath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard localFilePath.isEmpty == false,
                  FileManager.default.fileExists(atPath: localFilePath) else {
                throw ModelServiceError.missingLocalModelFile(modelIdentifier)
            }
            return ModelProviderDescriptor(
                source: .onDeviceModels,
                providerLabel: ModelServiceSource.onDeviceModels.providerLabel,
                modelIdentifier: modelIdentifier,
                baseURL: localFilePath,
                apiKey: nil,
                visionEnabled: vision
            )
        case .localModelServer:
            let modelIdentifier = settings.externalLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard modelIdentifier.isEmpty == false else {
                throw ModelServiceError.missingModelIdentifier
            }
            return ModelProviderDescriptor(
                source: .localModelServer,
                providerLabel: ModelServiceSource.localModelServer.providerLabel,
                modelIdentifier: modelIdentifier,
                baseURL: settings.externalLocalEndpoint.trimmingCharacters(in: .whitespacesAndNewlines),
                apiKey: nil,
                visionEnabled: vision
            )
        case .openAICompatibleHTTP:
            let apiKey = settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !apiKey.isEmpty else {
                throw ModelServiceError.missingAPIKey
            }
            let modelIdentifier = settings.openAIModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !modelIdentifier.isEmpty else {
                throw ModelServiceError.missingModelIdentifier
            }
            return ModelProviderDescriptor(
                source: .openAICompatibleHTTP,
                providerLabel: ModelServiceSource.openAICompatibleHTTP.providerLabel,
                modelIdentifier: modelIdentifier,
                baseURL: settings.openAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines),
                apiKey: apiKey,
                visionEnabled: vision
            )
        }
    }

    func generate(using descriptor: ModelProviderDescriptor, request: ModelGenerationRequest) async throws -> ModelGenerationResult {
        var finalText = ""
        for try await chunk in try streamGenerate(using: descriptor, request: request) {
            finalText = chunk.accumulatedText
        }

        let normalized = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            throw ModelServiceError.emptyResponse
        }

        return ModelGenerationResult(
            text: normalized,
            providerLabel: descriptor.providerLabel,
            modelIdentifier: descriptor.modelIdentifier,
            tokenCountInput: request.systemPrompt.split(whereSeparator: \.isWhitespace).count +
                request.additionalSystemMessages.joined(separator: " ").split(whereSeparator: \.isWhitespace).count +
                request.transcript.map(\.displayText).joined(separator: " ").split(whereSeparator: \.isWhitespace).count,
            tokenCountOutput: normalized.split(whereSeparator: \.isWhitespace).count
        )
    }

    func streamGenerate(
        using descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        let sourceStream: AsyncThrowingStream<ModelGenerationChunk, Error>
        switch descriptor.source {
        case .foundationModels:
            sourceStream = try FoundationModelsProvider().streamGenerate(using: descriptor, request: request)
        case .localModelServer:
            sourceStream = try OllamaNativeModelProvider().streamGenerate(using: descriptor, request: request)
        case .openAICompatibleHTTP:
            sourceStream = try OpenAIHTTPModelProvider().streamGenerate(using: descriptor, request: request)
        case .onDeviceModels:
            sourceStream = try AppleLocalModelProvider().streamGenerate(using: descriptor, request: request)
        }

        let requestPayload = AuditHistoryStore.makeLLMRequestPayload(
            providerLabel: descriptor.providerLabel,
            modelIdentifier: descriptor.modelIdentifier,
            request: request
        )

        return AsyncThrowingStream { continuation in
            let task = Task {
                let auditID = await MainActor.run {
                    try? AuditHistoryStore(modelContext: modelContext).startLLMCall(
                        providerLabel: descriptor.providerLabel,
                        modelIdentifier: descriptor.modelIdentifier,
                        requestPayload: requestPayload
                    ).id
                }
                var latestText = ""
                var latestReasoning: String?

                do {
                    for try await chunk in sourceStream {
                        latestText = chunk.accumulatedText
                        if let reasoning = chunk.accumulatedReasoning, reasoning.isEmpty == false {
                            latestReasoning = reasoning
                        }
                        continuation.yield(chunk)
                    }

                    if let auditID {
                        await MainActor.run {
                            try? AuditHistoryStore(modelContext: modelContext).completeEntry(
                                id: auditID,
                                status: .completed,
                                responsePayload: AuditHistoryStore.makeLLMResponsePayload(
                                    text: latestText,
                                    reasoning: latestReasoning
                                ),
                                errorText: nil
                            )
                        }
                    }
                    continuation.finish()
                } catch {
                    if let auditID {
                        await MainActor.run {
                            try? AuditHistoryStore(modelContext: modelContext).completeEntry(
                                id: auditID,
                                status: error is CancellationError ? .cancelled : .failed,
                                responsePayload: latestText.isEmpty
                                    ? nil
                                    : AuditHistoryStore.makeLLMResponsePayload(
                                        text: latestText,
                                        reasoning: latestReasoning
                                    ),
                                errorText: error.localizedDescription
                            )
                        }
                    }
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

private struct FoundationModelsProvider {
    func streamGenerate(
        using descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
#if canImport(FoundationModels)
        let normalizedIdentifier = descriptor.modelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedIdentifier.isEmpty || normalizedIdentifier == "apple.foundation.default" else {
            throw ModelServiceError.unsupportedFoundationModel(normalizedIdentifier)
        }

        let systemModel = SystemLanguageModel.default
        guard case .available = systemModel.availability else {
            throw ModelServiceError.foundationModelUnavailable(
                FoundationModelAvailability.describe(systemModel.availability)
            )
        }

        let instructions = request.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let session = instructions.isEmpty
            ? LanguageModelSession(model: systemModel)
            : LanguageModelSession(model: systemModel, instructions: instructions)
        let prompt = makePrompt(for: request)
        let options = GenerationOptions(temperature: request.temperature)

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var previous = ""
                    for try await snapshot in session.streamResponse(to: prompt, options: options) {
                        let content = snapshot.content
                        let delta = String(content.dropFirst(previous.count))
                        previous = content
                        continuation.yield(
                            ModelGenerationChunk(
                                textDelta: delta,
                                accumulatedText: content,
                                reasoningDelta: nil,
                                accumulatedReasoning: nil
                            )
                        )
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
#else
        throw ModelServiceError.unsupportedSource(.foundationModels)
#endif
    }

    #if canImport(FoundationModels)
    private func makePrompt(for request: ModelGenerationRequest) -> String {
        let additionalContext = request.additionalSystemMessages
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.isEmpty == false }
            .joined(separator: "\n\n")
        let transcript = request.transcript
            .suffix(12)
            .map { "\($0.role.displayName): \($0.displayText)" }
            .joined(separator: "\n\n")

        if transcript.isEmpty, additionalContext.isEmpty {
            return request.normalizedInput
        }

        let contextBlock = additionalContext.isEmpty
            ? ""
            : """
            Additional context:

            \(additionalContext)

            """

        return """
        \(contextBlock)Conversation so far:

        \(transcript)

        Reply to the latest user message:
        \(request.normalizedInput)
        """
    }
    #endif
}

private struct AppleLocalModelProvider {
    func streamGenerate(
        using descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        guard let modelFilePath = descriptor.baseURL,
              modelFilePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw ModelServiceError.missingLocalModelFile(descriptor.modelIdentifier)
        }

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let stream = try await OnDeviceModelService.shared.streamChat(
                        modelIdentifier: descriptor.modelIdentifier,
                        modelFilePath: modelFilePath,
                        request: request
                    )

                    for try await chunk in stream {
                        continuation.yield(chunk)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

private struct OllamaNativeModelProvider {
    func streamGenerate(
        using descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let stream = try await LocalModelServerService.shared.streamChat(
                        executableHint: descriptor.baseURL,
                        modelIdentifier: descriptor.modelIdentifier,
                        request: request
                    )

                    for try await chunk in stream {
                        continuation.yield(chunk)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

private struct OpenAIHTTPModelProvider {
    private static let logger = Logger(subsystem: "com.nexus.NexusClientSoftware", category: "ModelGeneration")
    private let defaultBaseURL = "https://api.openai.com/v1/"

    func streamGenerate(
        using descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        let configuredBaseURL = (descriptor.baseURL ?? defaultBaseURL).trimmingCharacters(in: .whitespacesAndNewlines)

        if descriptor.source == .openAICompatibleHTTP && (configuredBaseURL.isEmpty || configuredBaseURL == defaultBaseURL) && request.imageParts.isEmpty {
            guard let apiKey = descriptor.apiKey else {
                throw ModelServiceError.missingAPIKey
            }
            return try streamWithSwiftOpenAI(
                apiKey: apiKey,
                descriptor: descriptor,
                request: request
            )
        }

        return try streamWithCompatibleHTTP(
            baseURL: configuredBaseURL,
            apiKey: descriptor.apiKey,
            descriptor: descriptor,
            request: request
        )
    }

    private func streamWithSwiftOpenAI(
        apiKey: String,
        descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        let openAI = SwiftOpenAI(apiKey: apiKey)
        let chatMessages = makeSwiftOpenAIMessages(for: request)
        let model = try resolveOpenAIModel(identifier: descriptor.modelIdentifier)
        let optionalParameters = ChatCompletionsOptionalParameters(
            temperature: request.temperature,
            stream: true,
            maxTokens: 1200
        )

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let stream = try await openAI.createChatCompletionsStream(
                        model: model,
                        messages: chatMessages,
                        optionalParameters: optionalParameters
                    )
                    var accumulated = ""

                    for try await response in stream {
                        let delta = response.choices
                            .compactMap { $0.delta?.content }
                            .joined()
                        guard !delta.isEmpty else {
                            continue
                        }
                        accumulated += delta
                        continuation.yield(
                            ModelGenerationChunk(
                                textDelta: delta,
                                accumulatedText: accumulated,
                                reasoningDelta: nil,
                                accumulatedReasoning: nil
                            )
                        )
                    }

                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func streamWithCompatibleHTTP(
        baseURL: String,
        apiKey: String?,
        descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        guard let endpoint = OpenAICompatibleEndpointResolver.chatCompletionsURL(baseURL: baseURL) else {
            throw ModelServiceError.invalidBaseURL(baseURL)
        }

        let payload = CompatibleChatCompletionsRequest(
            model: descriptor.modelIdentifier,
            messages: makeCompatibleMessages(for: request),
            temperature: request.temperature,
            maxTokens: 1200,
            stream: true
        )

        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, apiKey.isEmpty == false {
            urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        urlRequest.httpBody = try JSONEncoder().encode(payload)

        Self.logger.debug(
            "Sending compatible chat completion request to \(endpoint.absoluteString, privacy: .public) with model \(descriptor.modelIdentifier, privacy: .public)"
        )

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await URLSession.shared.bytes(for: urlRequest)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw ModelServiceError.invalidHTTPResponse
                    }

                    Self.logger.debug(
                        "Compatible provider streaming response status=\(httpResponse.statusCode, privacy: .public)"
                    )

                    guard (200..<300).contains(httpResponse.statusCode) else {
                        var preview = ""
                        for try await line in bytes.lines.prefix(6) {
                            preview += line
                        }
                        throw ModelServiceError.httpFailure(httpResponse.statusCode, preview)
                    }

                    var accumulated = ""
                    var accumulatedReasoning = ""
                    for try await rawLine in bytes.lines {
                        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard line.hasPrefix("data:") else {
                            continue
                        }

                        let payloadLine = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
                        if payloadLine == "[DONE]" {
                            break
                        }

                        guard let data = payloadLine.data(using: .utf8) else {
                            continue
                        }

                        let responsePayload = try JSONDecoder().decode(CompatibleChatCompletionsStreamResponse.self, from: data)
                        let delta = responsePayload.choices
                            .compactMap { $0.delta?.content }
                            .joined()
                        let reasoningDelta = responsePayload.choices
                            .compactMap { $0.delta?.reasoningContent }
                            .joined()

                        if !reasoningDelta.isEmpty {
                            accumulatedReasoning += reasoningDelta
                        }

                        guard !delta.isEmpty || !reasoningDelta.isEmpty else {
                            continue
                        }

                        accumulated += delta
                        continuation.yield(
                            ModelGenerationChunk(
                                textDelta: delta,
                                accumulatedText: accumulated,
                                reasoningDelta: reasoningDelta.isEmpty ? nil : reasoningDelta,
                                accumulatedReasoning: accumulatedReasoning.isEmpty ? nil : accumulatedReasoning
                            )
                        )
                    }

                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func makeSwiftOpenAIMessages(for request: ModelGenerationRequest) -> [MessageChatGPT] {
        var messages = [MessageChatGPT(text: request.systemPrompt, role: .system)]
        messages.append(
            contentsOf: request.additionalSystemMessages.map { MessageChatGPT(text: $0, role: .system) }
        )
        messages.append(
            contentsOf: request.transcript.map { turn in
                MessageChatGPT(text: turn.displayText, role: swiftOpenAIRole(for: turn.role))
            }
        )
        let normalizedInput = request.normalizedInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalizedInput.isEmpty == false {
            messages.append(MessageChatGPT(text: normalizedInput, role: .user))
        }
        return messages
    }

    private func makeCompatibleMessages(for request: ModelGenerationRequest) -> [CompatibleChatMessage] {
        var messages = [CompatibleChatMessage(role: "system", content: request.systemPrompt)]
        messages.append(
            contentsOf: request.additionalSystemMessages.map { CompatibleChatMessage(role: "system", content: $0) }
        )
        messages.append(
            contentsOf: request.transcript.map { turn in
                CompatibleChatMessage(role: compatibleRole(for: turn.role), content: turn.displayText)
            }
        )
        let normalizedInput = request.normalizedInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalizedInput.isEmpty == false {
            if request.imageParts.isEmpty {
                messages.append(CompatibleChatMessage(role: "user", content: normalizedInput))
            } else {
                messages.append(CompatibleChatMessage(role: "user", content: normalizedInput, imageParts: request.imageParts))
            }
        }
        return messages
    }

    private func swiftOpenAIRole(for role: TurnRole) -> MessageRoleType {
        switch role {
        case .user:
            .user
        case .assistant:
            .assistant
        case .system, .tool:
            .system
        }
    }

    private func compatibleRole(for role: TurnRole) -> String {
        switch role {
        case .user:
            "user"
        case .assistant:
            "assistant"
        case .system, .tool:
            "system"
        }
    }

    private func resolveOpenAIModel(identifier: String) throws -> OpenAIModelType {
        switch identifier {
        case GPT4o.base.rawValue:
            .gpt4o(.base)
        case GPT4o.gpt_4o_2024_05_13.rawValue:
            .gpt4o(.gpt_4o_2024_05_13)
        case GPT4.base.rawValue:
            .gpt4(.base)
        case GPT4.gpt_4_turbo_2024_04_09.rawValue:
            .gpt4(.gpt_4_turbo_2024_04_09)
        case GPT4.gpt_4.rawValue:
            .gpt4(.gpt_4)
        case GPT4.gpt_4_turbo_preview.rawValue:
            .gpt4(.gpt_4_turbo_preview)
        case GPT4.gpt_4_0125_preview.rawValue:
            .gpt4(.gpt_4_0125_preview)
        case GPT4.gpt_4_1106_preview.rawValue:
            .gpt4(.gpt_4_1106_preview)
        case GPT4.gpt_4_1106_vision_preview.rawValue:
            .gpt4(.gpt_4_1106_vision_preview)
        case GPT4.gpt_4_vision_preview.rawValue:
            .gpt4(.gpt_4_vision_preview)
        case GPT4.gpt_4_32k.rawValue:
            .gpt4(.gpt_4_32k)
        case GPT4.gpt_4_0613.rawValue:
            .gpt4(.gpt_4_0613)
        case GPT4.gpt_4_32k_0613.rawValue:
            .gpt4(.gpt_4_32k_0613)
        case GPT3_5.turbo.rawValue:
            .gpt3_5(.turbo)
        case GPT3_5.gpt_3_5_turbo_0125.rawValue:
            .gpt3_5(.gpt_3_5_turbo_0125)
        case GPT3_5.gpt_3_5_turbo_1106.rawValue:
            .gpt3_5(.gpt_3_5_turbo_1106)
        case GPT3_5.gpt_3_5_turbo_instruct.rawValue:
            .gpt3_5(.gpt_3_5_turbo_instruct)
        default:
            throw ModelServiceError.unsupportedOpenAIModel(identifier)
        }
    }
}
