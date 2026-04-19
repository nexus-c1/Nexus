import Foundation
import SwiftData
import Testing
@testable import Nexus


func writeArchiveToTemporaryFile(
    entries: [SimpleZipArchive.Entry],
    fileExtension: String
) throws -> URL {
    let archive = try SimpleZipArchive.makeArchive(entries: entries)
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent(UUID().uuidString)
        .appendingPathExtension(fileExtension)
    try archive.write(to: url)
    return url
}

func promptInfoPlistData(
    name: String,
    entryPoint: String,
    temperature: Double
) throws -> Data {
    try PropertyListSerialization.data(
        fromPropertyList: [
            "Name": name,
            "Nickname": name,
            "Author": "Local Test",
            "Version": "1.0",
            "ShortDescription": "Imported prompt",
            "EntryPoint": entryPoint,
            "LLMTemperature": temperature
        ],
        format: .xml,
        options: 0
    )
}

func skillInfoPlistData(name: String, entryPoint: String) throws -> Data {
    try PropertyListSerialization.data(
        fromPropertyList: [
            "Name": name,
            "Nickname": name,
            "Author": "Local Test",
            "Version": "1.0",
            "ShortDescription": "Imported skill",
            "EntryPoint": entryPoint
        ],
        format: .xml,
        options: 0
    )
}

@MainActor
func makeNearbyLiveStateService(container: ModelContainer) -> NearbyLiveStateService {
    let suiteName = "NearbyLiveStateTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName) ?? .standard
    defaults.removePersistentDomain(forName: suiteName)
    return NearbyLiveStateService(
        modelContainer: container,
        continuitySettingsStore: ContinuitySettingsStore(
            modelContainer: container,
            defaults: defaults,
            runtimeICloudStatus: ICloudRuntimeStatus(
                containerIdentifier: nil,
                isCapabilityConfigured: false,
                userRequestedSyncAtLaunch: false,
                isCloudKitRuntimeEnabled: false,
                storageMode: .inMemory,
                launchErrorMessage: nil
            )
        )
    )
}

enum StaticConversationEngineFactory {
    @MainActor
    static func make() -> LocalConversationEngine {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        return LocalConversationEngine(
            modelContext: context,
            store: SwiftDataConversationStore(modelContext: context, deviceID: "test-device"),
            projectionService: DefaultConversationProjectionService(modelContext: context),
            router: LocalAgentRouter(),
            planner: LocalAgentPlanner(modelContext: context),
            toolExecutor: NoOpToolExecutor(),
            summarizer: LocalCheckpointSummarizer(
                store: SwiftDataConversationStore(modelContext: context, deviceID: "test-device"),
                modelContext: context
            ),
            modelService: UniversalAIModelService(modelContext: context)
        )
    }
}

struct StaticAIModelService: AIModelCallingService {
    let responseText: String
    let providerLabel: String
    let modelIdentifier: String

    init(
        responseText: String,
        providerLabel: String = "test-provider",
        modelIdentifier: String = "test-model"
    ) {
        self.responseText = responseText
        self.providerLabel = providerLabel
        self.modelIdentifier = modelIdentifier
    }

    func supportedSources() -> [ModelServiceSource] {
        [.openAICompatibleHTTP]
    }

    func activeProviderDescriptor() throws -> ModelProviderDescriptor {
        ModelProviderDescriptor(
            source: .openAICompatibleHTTP,
            providerLabel: providerLabel,
            modelIdentifier: modelIdentifier,
            baseURL: "https://api.openai.com/v1/",
            apiKey: "test-key",
            visionEnabled: false
        )
    }

    func generate(using descriptor: ModelProviderDescriptor, request: ModelGenerationRequest) async throws -> ModelGenerationResult {
        ModelGenerationResult(
            text: responseText,
            providerLabel: descriptor.providerLabel,
            modelIdentifier: descriptor.modelIdentifier,
            tokenCountInput: request.transcript.map(\.displayText).joined(separator: " ").split(whereSeparator: \.isWhitespace).count,
            tokenCountOutput: responseText.split(whereSeparator: \.isWhitespace).count
        )
    }

    func streamGenerate(
        using descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(
                ModelGenerationChunk(
                    textDelta: responseText,
                    accumulatedText: responseText,
                    reasoningDelta: nil,
                    accumulatedReasoning: nil
                )
            )
            continuation.finish()
        }
    }
}

@MainActor
struct StreamingChunksAIModelService: AIModelCallingService {
    let chunks: [String]

    func supportedSources() -> [ModelServiceSource] {
        [.openAICompatibleHTTP]
    }

    func activeProviderDescriptor() throws -> ModelProviderDescriptor {
        ModelProviderDescriptor(
            source: .openAICompatibleHTTP,
            providerLabel: "streaming-provider",
            modelIdentifier: "streaming-model",
            baseURL: "https://api.openai.com/v1/",
            apiKey: "test-key",
            visionEnabled: false
        )
    }

    func generate(using descriptor: ModelProviderDescriptor, request: ModelGenerationRequest) async throws -> ModelGenerationResult {
        let text = chunks.last ?? ""
        return ModelGenerationResult(
            text: text,
            providerLabel: descriptor.providerLabel,
            modelIdentifier: descriptor.modelIdentifier,
            tokenCountInput: request.transcript.map(\.displayText).joined(separator: " ").split(whereSeparator: \.isWhitespace).count,
            tokenCountOutput: text.split(whereSeparator: \.isWhitespace).count
        )
    }

    func streamGenerate(
        using descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        AsyncThrowingStream { continuation in
            for chunk in chunks {
                continuation.yield(
                    ModelGenerationChunk(
                        textDelta: chunk,
                        accumulatedText: chunk,
                        reasoningDelta: nil,
                        accumulatedReasoning: nil
                    )
                )
            }
            continuation.finish()
        }
    }
}

@MainActor
final class CapturingAIModelService: AIModelCallingService {
    let responseText: String
    var lastRequest: ModelGenerationRequest?

    init(responseText: String) {
        self.responseText = responseText
    }

    func supportedSources() -> [ModelServiceSource] {
        [.openAICompatibleHTTP]
    }

    func activeProviderDescriptor() throws -> ModelProviderDescriptor {
        ModelProviderDescriptor(
            source: .openAICompatibleHTTP,
            providerLabel: "capturing-provider",
            modelIdentifier: "capturing-model",
            baseURL: "https://api.openai.com/v1/",
            apiKey: "test-key",
            visionEnabled: false
        )
    }

    func generate(using descriptor: ModelProviderDescriptor, request: ModelGenerationRequest) async throws -> ModelGenerationResult {
        lastRequest = request
        return ModelGenerationResult(
            text: responseText,
            providerLabel: descriptor.providerLabel,
            modelIdentifier: descriptor.modelIdentifier,
            tokenCountInput: request.transcript.map(\.displayText).joined(separator: " ").split(whereSeparator: \.isWhitespace).count,
            tokenCountOutput: responseText.split(whereSeparator: \.isWhitespace).count
        )
    }

    func streamGenerate(
        using descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        lastRequest = request
        return AsyncThrowingStream { continuation in
            continuation.yield(
                ModelGenerationChunk(
                    textDelta: responseText,
                    accumulatedText: responseText,
                    reasoningDelta: nil,
                    accumulatedReasoning: nil
                )
            )
            continuation.finish()
        }
    }
}
