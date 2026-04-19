import Foundation
import SwiftData
import ImageIO
import UniformTypeIdentifiers
import Vision

enum BranchType: String, Codable, CaseIterable, Sendable {
    case normal
    case deviceConflict
    case recovery
    case manualFork
    case mergeResult

    var displayName: String {
        switch self {
        case .normal:
            AppLocalization.string("Normal", default: "Normal")
        case .deviceConflict:
            AppLocalization.string("Device Conflict", default: "Device Conflict")
        case .recovery:
            AppLocalization.string("Recovery", default: "Recovery")
        case .manualFork:
            AppLocalization.string("Manual Fork", default: "Manual Fork")
        case .mergeResult:
            AppLocalization.string("Merge Result", default: "Merge Result")
        }
    }
}

enum TurnRole: String, Codable, CaseIterable, Sendable {
    case user
    case assistant
    case system
    case tool

    var displayName: String {
        switch self {
        case .user:
            AppLocalization.string("User", default: "User")
        case .assistant:
            AppLocalization.string("Assistant", default: "Assistant")
        case .system:
            AppLocalization.string("System Role", default: "System")
        case .tool:
            AppLocalization.string("Tool", default: "Tool")
        }
    }
}

enum TurnStatus: String, Codable, CaseIterable, Sendable {
    case pending
    case generating
    case complete
    case interrupted
    case failed
}

enum MessagePartType: String, Codable, CaseIterable, Sendable {
    case text
    case attachment
    case citation
    case toolTrace
    case summary
}

enum MergeStrategy: String, Codable, CaseIterable, Sendable {
    case syntheticContinuation
    case manualSelection
}

enum MergeRecordStatus: String, Codable, CaseIterable, Sendable {
    case proposed
    case accepted
    case completed
}

enum FinishReason: String, Codable, CaseIterable, Sendable {
    case completed
    case interrupted
    case failed
}

enum AccuracyDetectionStatus: String, Codable, CaseIterable, Sendable {
    case pending
    case evaluating
    case completed
    case failed
}

enum ViolenceDetectionStatus: String, Codable, CaseIterable, Sendable {
    case pending
    case evaluating
    case completed
    case failed
}

enum ToolCallStatus: String, Codable, CaseIterable, Sendable {
    case running
    case completed
    case failed
}

enum ConversationToolAccessMode: String, Codable, CaseIterable, Sendable {
    case inherit
    case disabled
    case readOnly
    case standard
}

enum ModelServiceSource: String, Codable, CaseIterable, Sendable {
    case foundationModels
    case onDeviceModels
    case localModelServer
    case openAICompatibleHTTP

    var displayName: String {
        switch self {
        case .foundationModels:
            AppLocalization.string("Foundation Models", default: "Foundation Models")
        case .onDeviceModels:
            AppLocalization.string("On-Device Models", default: "On-Device Models")
        case .localModelServer:
            AppLocalization.string("Local Model Server", default: "Local Model Server")
        case .openAICompatibleHTTP:
            AppLocalization.string("OpenAI Compatible HTTP", default: "OpenAI Compatible HTTP")
        }
    }

    var oobeDescription: String {
        switch self {
        case .foundationModels:
            AppLocalization.string("Use Apple's built-in Foundation Models runtime when the current device supports it.", default: "Use Apple's built-in Foundation Models runtime when the current device supports it.")
        case .onDeviceModels:
            AppLocalization.string("Run downloaded GGUF models directly inside Nexus as on-device models.", default: "Run downloaded GGUF models directly inside Nexus as on-device models.")
        case .localModelServer:
            AppLocalization.string("Connect Nexus to a local model server such as Ollama.", default: "Connect Nexus to a local model server such as Ollama.")
        case .openAICompatibleHTTP:
            AppLocalization.string("Connect to OpenAI or any OpenAI-compatible HTTP endpoint with an API key.", default: "Connect to OpenAI or any OpenAI-compatible HTTP endpoint with an API key.")
        }
    }

    var oobeDetailTitle: String {
        switch self {
        case .foundationModels:
            AppLocalization.string("Foundation Models", default: "Foundation Models")
        case .onDeviceModels:
            AppLocalization.string("On-Device Models", default: "On-Device Models")
        case .localModelServer:
            AppLocalization.string("Local Model Server", default: "Local Model Server")
        case .openAICompatibleHTTP:
            AppLocalization.string("OpenAI HTTP", default: "OpenAI HTTP")
        }
    }

    var oobeDetailSubtitle: String {
        switch self {
        case .foundationModels:
            AppLocalization.string("Review the built-in Apple runtime availability for this device.", default: "Review the built-in Apple runtime availability for this device.")
        case .onDeviceModels:
            AppLocalization.string("Choose which on-device model Nexus should run locally.", default: "Choose which on-device model Nexus should run locally.")
        case .localModelServer:
            AppLocalization.string("Enter the connection details for your local model server.", default: "Enter the connection details for your local model server.")
        case .openAICompatibleHTTP:
            AppLocalization.string("Enter the connection details for your OpenAI-compatible HTTP provider.", default: "Enter the connection details for your OpenAI-compatible HTTP provider.")
        }
    }

    var providerLabel: String {
        switch self {
        case .foundationModels:
            "foundation-models"
        case .onDeviceModels:
            "on-device-models"
        case .localModelServer:
            "local-model-server"
        case .openAICompatibleHTTP:
            "openai-compatible-http"
        }
    }

    static func fromProviderLabel(_ providerLabel: String) -> ModelServiceSource? {
        switch providerLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "foundation-models", "com.apple.foundationmodel", "com.apple.foundationmodels", "apple.foundation.default":
            .foundationModels
        case "on-device-models", "apple-local-runtime":
            .onDeviceModels
        case "local-model-server", "external-local-runtime", "local-runtime":
            .localModelServer
        case "openai-compatible-http", "openai", "openai-api":
            .openAICompatibleHTTP
        default:
            nil
        }
    }

    static func displayName(forProviderLabel providerLabel: String) -> String {
        if let source = fromProviderLabel(providerLabel) {
            switch source {
            case .foundationModels:
                return AppLocalization.string("Foundation Model Framework", default: "Foundation Model Framework")
            default:
                return source.displayName
            }
        }

        return providerLabel
    }

    static func displayLabel(forProviderLabel providerLabel: String, modelIdentifier: String?) -> String {
        let normalizedModelIdentifier = modelIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if fromProviderLabel(providerLabel) == .openAICompatibleHTTP, normalizedModelIdentifier.isEmpty == false {
            return normalizedModelIdentifier
        }
        return displayName(forProviderLabel: providerLabel)
    }
}

enum ChatNamingMode: String, Codable, CaseIterable, Sendable {
    case afterFirstMessage
    case afterFirstResponse
    case off

    var displayName: String {
        switch self {
        case .afterFirstMessage:
            AppLocalization.string("After First Message", default: "After First Message")
        case .afterFirstResponse:
            AppLocalization.string("After First Response", default: "After First Response")
        case .off:
            AppLocalization.string("Off", default: "Off")
        }
    }

    var description: String {
        switch self {
        case .afterFirstMessage:
            AppLocalization.string("Generate a short title in parallel as soon as the first message is sent.", default: "Generate a short title in parallel as soon as the first message is sent.")
        case .afterFirstResponse:
            AppLocalization.string("Wait for the first answer, then title the chat from the question and reply.", default: "Wait for the first answer, then title the chat from the question and reply.")
        case .off:
            AppLocalization.string("Leave new chats on the default title until you rename them manually.", default: "Leave new chats on the default title until you rename them manually.")
        }
    }
}

enum ProjectStorageDomain: String, Codable, CaseIterable, Sendable {
    case managedICloud
    case localWorkspace

    var displayName: String {
        switch self {
        case .managedICloud:
            AppLocalization.string("Managed iCloud Workspace", default: "Managed iCloud Workspace")
        case .localWorkspace:
            AppLocalization.string("Local Workspace", default: "Local Workspace")
        }
    }
}
