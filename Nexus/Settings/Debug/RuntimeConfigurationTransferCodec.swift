import Foundation
import SwiftData
import CryptoKit

struct RuntimeConfigurationTransferPayload: Codable {
    let version: Int
    let activeSource: ModelServiceSource
    let foundationModelIdentifier: String?
    let appleManagedLocalModelIdentifier: String?
    let appleManagedLocalDisplayName: String?
    let appleManagedLocalDownloadURL: String?
    let appleManagedLocalSourceLabel: String?
    let appleManagedLocalDetailsText: String?
    let appleManagedLocalExpectedSizeBytes: Int64?
    let externalLocalEndpoint: String?
    let externalLocalModelIdentifier: String?
    let openAIBaseURL: String?
    let openAIAPIKey: String?
    let openAIModelIdentifier: String?
}

enum RuntimeConfigurationTransferCodec {
    private static let prefix = "nexus-runtime://v1/"
    private static let secret = "nexus.runtime.transfer.v1.offline.codec"

    static func encode(settings: ModelServiceSettings, modelContext: ModelContext) throws -> String {
        let payload = try makePayload(from: settings, modelContext: modelContext)
        let data = try JSONEncoder().encode(payload)
        let sealedBox = try AES.GCM.seal(data, using: symmetricKey)
        guard let combined = sealedBox.combined else {
            throw RuntimeConfigurationTransferError.encodingFailed
        }
        return prefix + combined.base64EncodedString()
    }

    static func decode(_ encodedText: String) throws -> RuntimeConfigurationTransferPayload {
        let trimmed = encodedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let base64 = trimmed.hasPrefix(prefix) ? String(trimmed.dropFirst(prefix.count)) : trimmed

        guard let combined = Data(base64Encoded: base64) else {
            throw RuntimeConfigurationTransferError.invalidCode
        }

        let sealedBox = try AES.GCM.SealedBox(combined: combined)
        let decrypted = try AES.GCM.open(sealedBox, using: symmetricKey)
        return try JSONDecoder().decode(RuntimeConfigurationTransferPayload.self, from: decrypted)
    }

    @MainActor
    static func apply(_ payload: RuntimeConfigurationTransferPayload, to settings: ModelServiceSettings, modelContext: ModelContext) throws {
        settings.activeSource = payload.activeSource

        switch payload.activeSource {
        case .foundationModels:
            if let foundationModelIdentifier = payload.foundationModelIdentifier {
                settings.foundationModelIdentifier = foundationModelIdentifier
            }
        case .onDeviceModels:
            if let appleManagedLocalModelIdentifier = payload.appleManagedLocalModelIdentifier,
               let appleManagedLocalDisplayName = payload.appleManagedLocalDisplayName,
               let appleManagedLocalDownloadURL = payload.appleManagedLocalDownloadURL {
                let asset = try LocalRuntimeLibraryService.createDownloadEntry(
                    displayName: appleManagedLocalDisplayName,
                    runtimeModelIdentifier: appleManagedLocalModelIdentifier,
                    downloadURL: appleManagedLocalDownloadURL,
                    sourceLabel: payload.appleManagedLocalSourceLabel,
                    detailsText: payload.appleManagedLocalDetailsText,
                    modelContext: modelContext
                )
                if let expectedSize = payload.appleManagedLocalExpectedSizeBytes {
                    asset.expectedSizeBytes = expectedSize
                }
                settings.appleManagedLocalModelIdentifier = asset.runtimeModelIdentifier
            } else {
                settings.appleManagedLocalModelIdentifier = payload.appleManagedLocalModelIdentifier ?? ""
            }
        case .localModelServer:
            settings.externalLocalEndpoint = payload.externalLocalEndpoint ?? ""
            settings.externalLocalModelIdentifier = payload.externalLocalModelIdentifier ?? ""
        case .openAICompatibleHTTP:
            settings.openAIBaseURL = payload.openAIBaseURL ?? settings.openAIBaseURL
            settings.openAIAPIKey = payload.openAIAPIKey ?? ""
            settings.openAIModelIdentifier = payload.openAIModelIdentifier ?? settings.openAIModelIdentifier
        }

        settings.updatedAt = .now
        try modelContext.save()
    }

    private static func makePayload(from settings: ModelServiceSettings, modelContext: ModelContext) throws -> RuntimeConfigurationTransferPayload {
        switch settings.activeSource {
        case .foundationModels:
            return RuntimeConfigurationTransferPayload(
                version: 1,
                activeSource: .foundationModels,
                foundationModelIdentifier: settings.foundationModelIdentifier,
                appleManagedLocalModelIdentifier: nil,
                appleManagedLocalDisplayName: nil,
                appleManagedLocalDownloadURL: nil,
                appleManagedLocalSourceLabel: nil,
                appleManagedLocalDetailsText: nil,
                appleManagedLocalExpectedSizeBytes: nil,
                externalLocalEndpoint: nil,
                externalLocalModelIdentifier: nil,
                openAIBaseURL: nil,
                openAIAPIKey: nil,
                openAIModelIdentifier: nil
            )
        case .onDeviceModels:
            let selectedIdentifier = settings.appleManagedLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            let asset = selectedIdentifier.isEmpty ? nil : try currentOnDeviceModelAsset(
                modelIdentifier: selectedIdentifier,
                modelContext: modelContext
            )
            return RuntimeConfigurationTransferPayload(
                version: 1,
                activeSource: .onDeviceModels,
                foundationModelIdentifier: nil,
                appleManagedLocalModelIdentifier: settings.appleManagedLocalModelIdentifier,
                appleManagedLocalDisplayName: asset?.displayName,
                appleManagedLocalDownloadURL: asset?.downloadURL,
                appleManagedLocalSourceLabel: asset?.sourceLabel,
                appleManagedLocalDetailsText: asset?.detailsText,
                appleManagedLocalExpectedSizeBytes: asset?.expectedSizeBytes ?? asset?.sizeBytes,
                externalLocalEndpoint: nil,
                externalLocalModelIdentifier: nil,
                openAIBaseURL: nil,
                openAIAPIKey: nil,
                openAIModelIdentifier: nil
            )
        case .localModelServer:
            return RuntimeConfigurationTransferPayload(
                version: 1,
                activeSource: .localModelServer,
                foundationModelIdentifier: nil,
                appleManagedLocalModelIdentifier: nil,
                appleManagedLocalDisplayName: nil,
                appleManagedLocalDownloadURL: nil,
                appleManagedLocalSourceLabel: nil,
                appleManagedLocalDetailsText: nil,
                appleManagedLocalExpectedSizeBytes: nil,
                externalLocalEndpoint: settings.externalLocalEndpoint,
                externalLocalModelIdentifier: settings.externalLocalModelIdentifier,
                openAIBaseURL: nil,
                openAIAPIKey: nil,
                openAIModelIdentifier: nil
            )
        case .openAICompatibleHTTP:
            return RuntimeConfigurationTransferPayload(
                version: 1,
                activeSource: .openAICompatibleHTTP,
                foundationModelIdentifier: nil,
                appleManagedLocalModelIdentifier: nil,
                appleManagedLocalDisplayName: nil,
                appleManagedLocalDownloadURL: nil,
                appleManagedLocalSourceLabel: nil,
                appleManagedLocalDetailsText: nil,
                appleManagedLocalExpectedSizeBytes: nil,
                externalLocalEndpoint: nil,
                externalLocalModelIdentifier: nil,
                openAIBaseURL: settings.openAIBaseURL,
                openAIAPIKey: settings.openAIAPIKey,
                openAIModelIdentifier: settings.openAIModelIdentifier
            )
        }
    }

    private static var symmetricKey: SymmetricKey {
        let hash = SHA256.hash(data: Data(secret.utf8))
        return SymmetricKey(data: Data(hash))
    }

    private static func currentOnDeviceModelAsset(
        modelIdentifier: String,
        modelContext: ModelContext
    ) throws -> LocalRuntimeModelAsset? {
        let descriptor = FetchDescriptor<LocalRuntimeModelAsset>()
        let models = try modelContext.fetch(descriptor)
        return models.first(where: {
            $0.runtimeModelIdentifier.caseInsensitiveCompare(modelIdentifier) == .orderedSame
        })
    }
}

enum RuntimeConfigurationTransferError: LocalizedError {
    case invalidCode
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .invalidCode:
            AppLocalization.string("The runtime configuration code is invalid or unreadable.", default: "The runtime configuration code is invalid or unreadable.")
        case .encodingFailed:
            AppLocalization.string("Nexus could not encode the runtime configuration.", default: "Nexus could not encode the runtime configuration.")
        }
    }
}
