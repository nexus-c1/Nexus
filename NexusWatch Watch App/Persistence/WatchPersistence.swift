import Foundation
import SwiftData

struct WatchModelProviderDescriptor: Sendable {
    let source: ModelServiceSource
    let providerLabel: String
    let modelIdentifier: String
    let baseURL: String?
    let apiKey: String?
}

struct WatchModelGenerationRequest: Sendable {
    let conversationID: UUID
    let normalizedInput: String
    let systemPrompt: String
    let contextBlocks: [ModelPromptContextBlock]
    let transcript: [WatchProjectedTurn]
    let temperature: Double

    var additionalSystemMessages: [String] {
        contextBlocks.map(\.renderedMessage)
    }
}

struct WatchModelGenerationChunk: Sendable {
    let textDelta: String
    let accumulatedText: String
}

enum WatchConversationDataError: LocalizedError {
    case branchNotFound(UUID)
    case conversationNotFound(UUID)
    case turnNotFound(UUID)
    case emptyTurnText
    case missingSettings
    case missingAPIKey
    case missingModelIdentifier
    case invalidBaseURL(String)
    case invalidHTTPResponse
    case httpFailure(Int, String)
    case unsupportedSource(ModelServiceSource)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .branchNotFound(let id):
            "Branch not found: \(id.uuidString)"
        case .conversationNotFound(let id):
            "Conversation not found: \(id.uuidString)"
        case .turnNotFound(let id):
            "Turn not found: \(id.uuidString)"
        case .emptyTurnText:
            "Turn text cannot be empty."
        case .missingSettings:
            "No model settings were found."
        case .missingAPIKey:
            "The API key is missing."
        case .missingModelIdentifier:
            "No model is selected."
        case .invalidBaseURL(let value):
            "The configured base URL is invalid: \(value)"
        case .invalidHTTPResponse:
            "The provider returned a non-HTTP response."
        case .httpFailure(let statusCode, let preview):
            "The provider request failed with status \(statusCode). \(preview)"
        case .unsupportedSource(let source):
            "\(source.displayName) is not available on Apple Watch yet."
        case .emptyResponse:
            "The model returned an empty response."
        }
    }
}

enum WatchPersistenceController {
    private static let sharedContainerIdentifier = "iCloud.com.ibeyondnav.NexusClientSoftware"

    private static let bootstrap = makeBootstrap()
    static let sharedModelContainer: ModelContainer = bootstrap.modelContainer
    static let runtimeStatus: WatchICloudRuntimeStatus = bootstrap.status

    private static func makeBootstrap() -> (modelContainer: ModelContainer, status: WatchICloudRuntimeStatus) {
        let schema = Schema([
            Project.self,
            Conversation.self,
            Branch.self,
            Turn.self,
            MessagePart.self,
            ModelServiceSettings.self
        ])

        let cloudConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .automatic
        )

        do {
            return (
                try ModelContainer(for: schema, configurations: [cloudConfiguration]),
                WatchICloudRuntimeStatus(
                    containerIdentifier: sharedContainerIdentifier,
                    isCloudKitRuntimeEnabled: true,
                    storageMode: .cloudKit
                )
            )
        } catch {
            let localConfiguration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: false,
                cloudKitDatabase: .none
            )

            if let localContainer = try? ModelContainer(for: schema, configurations: [localConfiguration]) {
                return (
                    localContainer,
                    WatchICloudRuntimeStatus(
                        containerIdentifier: sharedContainerIdentifier,
                        isCloudKitRuntimeEnabled: false,
                        storageMode: .localPersistent
                    )
                )
            }

            let memoryConfiguration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            return (
                try! ModelContainer(for: schema, configurations: [memoryConfiguration]),
                WatchICloudRuntimeStatus(
                    containerIdentifier: sharedContainerIdentifier,
                    isCloudKitRuntimeEnabled: false,
                    storageMode: .inMemory
                )
            )
        }
    }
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
            for duplicate in matches where duplicate.persistentModelID != settings.persistentModelID {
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
        if didChange {
            try? modelContext.save()
        }
    }
}
