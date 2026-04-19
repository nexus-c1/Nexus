import Foundation
#if canImport(SwiftLlama)
import SwiftLlama
#endif

actor OnDeviceModelService {
    static let shared = OnDeviceModelService()

#if canImport(SwiftLlama)
    private var loadedModelPath: String?
    private var llamaService: LlamaService?
#endif

    func verifyAvailability(modelIdentifier: String, modelFilePath: String?) async throws {
        let normalizedIdentifier = modelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedIdentifier.isEmpty == false else {
            throw ModelServiceError.missingModelIdentifier
        }

        guard let modelFilePath,
              modelFilePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
              FileManager.default.fileExists(atPath: modelFilePath) else {
            throw ModelServiceError.missingLocalModelFile(normalizedIdentifier)
        }

#if canImport(SwiftLlama)
        _ = try service(for: modelFilePath)
#else
        throw ModelServiceError.localRuntimeUnavailableInBuild
#endif
    }

    func preload(modelIdentifier: String, modelFilePath: String) async throws {
#if canImport(SwiftLlama)
        try await verifyAvailability(modelIdentifier: modelIdentifier, modelFilePath: modelFilePath)
        _ = try service(for: modelFilePath)
#else
        throw ModelServiceError.localRuntimeUnavailableInBuild
#endif
    }

    func unloadCurrentModel() async {
#if canImport(SwiftLlama)
        if let llamaService {
            await llamaService.stopCompletion()
        }
        llamaService = nil
        loadedModelPath = nil
#endif
    }

    func isLoaded(modelFilePath: String) async -> Bool {
#if canImport(SwiftLlama)
        return loadedModelPath == modelFilePath && llamaService != nil
#else
        return false
#endif
    }

    func streamChat(
        modelIdentifier: String,
        modelFilePath: String,
        request: ModelGenerationRequest
    ) async throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
#if canImport(SwiftLlama)
        try await verifyAvailability(modelIdentifier: modelIdentifier, modelFilePath: modelFilePath)
        let service = try service(for: modelFilePath)
        let sampling = LlamaSamplingConfig(
            temperature: CFloat(request.temperature),
            seed: UInt32.random(in: 0...UInt32.max),
            topP: 0.95,
            topK: 40
        )

        let messages = makeMessages(for: request)
        let stream = try await service.streamCompletion(of: messages, samplingConfig: sampling)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var accumulated = ""
                    for try await token in stream {
                        accumulated += token
                        continuation.yield(
                            ModelGenerationChunk(
                                textDelta: token,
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
                Task {
                    await service.stopCompletion()
                }
            }
        }
#else
        throw ModelServiceError.localRuntimeUnavailableInBuild
#endif
    }

#if canImport(SwiftLlama)
    private func service(for modelFilePath: String) throws -> LlamaService {
        if loadedModelPath != modelFilePath || llamaService == nil {
            let modelURL = URL(fileURLWithPath: modelFilePath)
            let config = LlamaConfig(
                batchSize: 512,
                maxTokenCount: 4096,
                useGPU: true
            )
            llamaService = LlamaService(modelUrl: modelURL, config: config)
            loadedModelPath = modelFilePath
        }

        guard let llamaService else {
            throw ModelServiceError.localRuntimeFailedToInitialize
        }
        return llamaService
    }

    private func makeMessages(for request: ModelGenerationRequest) -> [LlamaChatMessage] {
        var messages: [LlamaChatMessage] = []
        let systemPrompt = request.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if systemPrompt.isEmpty == false {
            messages.append(LlamaChatMessage(role: .system, content: systemPrompt))
        }

        let transcriptMessages = request.transcript.suffix(12).compactMap { turn -> LlamaChatMessage? in
            let content = turn.displayText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard content.isEmpty == false else {
                return nil
            }

            switch turn.role {
            case .assistant:
                return LlamaChatMessage(role: .assistant, content: content)
            case .user:
                return LlamaChatMessage(role: .user, content: content)
            case .system:
                return LlamaChatMessage(role: .system, content: content)
            case .tool:
                return LlamaChatMessage(role: .user, content: "Tool output:\n\(content)")
            }
        }
        messages.append(contentsOf: transcriptMessages)
        messages.append(LlamaChatMessage(role: .user, content: request.normalizedInput))
        return messages
    }
#endif
}
