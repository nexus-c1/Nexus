import Foundation

struct DriveSyncResult: Sendable {
    let rootDirectoryURL: URL
    let remoteConfiguration: DriveConfiguration?
}

struct DriveSyncProgress: Sendable {
    enum Phase: Sendable, Equatable {
        case preparing
        case resolvingContainer
        case scanningChats
        case applyingDeletions
        case applyingRemoteChats
        case publishingLocalChats
        case syncingConfiguration
        case finalizing
    }

    let phase: Phase
    let completedUnitCount: Int
    let totalUnitCount: Int

    var fractionComplete: Double {
        guard totalUnitCount > 0 else {
            return 1
        }
        return min(max(Double(completedUnitCount) / Double(totalUnitCount), 0), 1)
    }
}

struct SyncDirectories: Sendable {
    let root: URL
    let chats: URL
    let config: URL
}

struct VisibleMirrorDirectories: Sendable {
    let root: URL
    let chats: URL
    let config: URL
}

struct DriveConfiguration: Codable, Sendable, Equatable {
    let generatedAt: Date
    let continuity: ContinuityConfiguration
    let modelSettings: ModelSettingsConfiguration

    private enum CodingKeys: String, CodingKey {
        case generatedAt
        case continuity
        case modelSettings
    }

    init(generatedAt: Date, continuity: ContinuityConfiguration, modelSettings: ModelSettingsConfiguration) {
        self.generatedAt = generatedAt
        self.continuity = continuity
        self.modelSettings = modelSettings
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        generatedAt = try container.decode(Date.self, forKey: .generatedAt)
        continuity = try container.decode(ContinuityConfiguration.self, forKey: .continuity)
        modelSettings = try container.decode(ModelSettingsConfiguration.self, forKey: .modelSettings)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(generatedAt, forKey: .generatedAt)
        try container.encode(continuity, forKey: .continuity)
        try container.encode(modelSettings, forKey: .modelSettings)
    }

    func redactedForVisibleMirror() -> DriveConfiguration {
        var redactedModelSettings = modelSettings
        redactedModelSettings.openAIAPIKey = ""
        return DriveConfiguration(
            generatedAt: generatedAt,
            continuity: continuity,
            modelSettings: redactedModelSettings
        )
    }
}

struct ContinuityConfiguration: Codable, Sendable, Equatable {
    let handoffEnabled: Bool
    let nearbyDiscoveryEnabled: Bool
    let iCloudStorageEnabled: Bool

    private enum CodingKeys: String, CodingKey {
        case handoffEnabled
        case nearbyDiscoveryEnabled
        case iCloudStorageEnabled
    }

    init(handoffEnabled: Bool, nearbyDiscoveryEnabled: Bool, iCloudStorageEnabled: Bool) {
        self.handoffEnabled = handoffEnabled
        self.nearbyDiscoveryEnabled = nearbyDiscoveryEnabled
        self.iCloudStorageEnabled = iCloudStorageEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        handoffEnabled = try container.decode(Bool.self, forKey: .handoffEnabled)
        nearbyDiscoveryEnabled = try container.decode(Bool.self, forKey: .nearbyDiscoveryEnabled)
        iCloudStorageEnabled = try container.decode(Bool.self, forKey: .iCloudStorageEnabled)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(handoffEnabled, forKey: .handoffEnabled)
        try container.encode(nearbyDiscoveryEnabled, forKey: .nearbyDiscoveryEnabled)
        try container.encode(iCloudStorageEnabled, forKey: .iCloudStorageEnabled)
    }
}

struct ModelSettingsConfiguration: Codable, Sendable, Equatable {
    var activeSourceRawValue: String
    var workshopBaseURL: String
    var preferredAssistantName: String
    var preferredUserName: String
    var customSystemPrompt: String
    var selectedSystemPromptPackageIdentifier: String
    var customChatNamingPrompt: String
    var selectedChatNamingPromptPackageIdentifier: String
    var customNodeNamingPrompt: String
    var selectedNodeNamingPromptPackageIdentifier: String
    var skillsEnabled: Bool
    var normalResponseTemperature: Double
    var mergeTemperature: Double
    var chatTitleTemperature: Double
    var nodeTitleTemperature: Double
    var chatNamingModeRawValue: String
    var chatNamingModelIdentifier: String
    var periodicChatNamingEnabled: Bool
    var periodicChatNamingInterval: Int
    var autoApprovePeriodicChatRename: Bool
    var resetAutoRenameCountOnToolRename: Bool
    var nodeNamingEnabled: Bool
    var nodeNamingModelIdentifier: String
    var mergeModelIdentifier: String
    var foundationModelIdentifier: String
    var appleManagedLocalModelIdentifier: String
    var externalLocalEndpoint: String
    var externalLocalModelIdentifier: String
    var openAIBaseURL: String
    var openAIAPIKey: String
    var openAIModelIdentifier: String

    private enum CodingKeys: String, CodingKey {
        case activeSourceRawValue
        case workshopBaseURL
        case preferredAssistantName
        case preferredUserName
        case customSystemPrompt
        case selectedSystemPromptPackageIdentifier
        case customChatNamingPrompt
        case selectedChatNamingPromptPackageIdentifier
        case customNodeNamingPrompt
        case selectedNodeNamingPromptPackageIdentifier
        case skillsEnabled
        case normalResponseTemperature
        case mergeTemperature
        case chatTitleTemperature
        case nodeTitleTemperature
        case chatNamingModeRawValue
        case chatNamingModelIdentifier
        case periodicChatNamingEnabled
        case periodicChatNamingInterval
        case autoApprovePeriodicChatRename
        case resetAutoRenameCountOnToolRename
        case nodeNamingEnabled
        case nodeNamingModelIdentifier
        case mergeModelIdentifier
        case foundationModelIdentifier
        case appleManagedLocalModelIdentifier
        case externalLocalEndpoint
        case externalLocalModelIdentifier
        case openAIBaseURL
        case openAIAPIKey
        case openAIModelIdentifier
    }

    init(
        activeSourceRawValue: String,
        workshopBaseURL: String,
        preferredAssistantName: String,
        preferredUserName: String,
        customSystemPrompt: String,
        selectedSystemPromptPackageIdentifier: String,
        customChatNamingPrompt: String,
        selectedChatNamingPromptPackageIdentifier: String,
        customNodeNamingPrompt: String,
        selectedNodeNamingPromptPackageIdentifier: String,
        skillsEnabled: Bool,
        normalResponseTemperature: Double,
        mergeTemperature: Double,
        chatTitleTemperature: Double,
        nodeTitleTemperature: Double,
        chatNamingModeRawValue: String,
        chatNamingModelIdentifier: String,
        periodicChatNamingEnabled: Bool,
        periodicChatNamingInterval: Int,
        autoApprovePeriodicChatRename: Bool,
        resetAutoRenameCountOnToolRename: Bool,
        nodeNamingEnabled: Bool,
        nodeNamingModelIdentifier: String,
        mergeModelIdentifier: String,
        foundationModelIdentifier: String,
        appleManagedLocalModelIdentifier: String,
        externalLocalEndpoint: String,
        externalLocalModelIdentifier: String,
        openAIBaseURL: String,
        openAIAPIKey: String,
        openAIModelIdentifier: String
    ) {
        self.activeSourceRawValue = activeSourceRawValue
        self.workshopBaseURL = workshopBaseURL
        self.preferredAssistantName = preferredAssistantName
        self.preferredUserName = preferredUserName
        self.customSystemPrompt = customSystemPrompt
        self.selectedSystemPromptPackageIdentifier = selectedSystemPromptPackageIdentifier
        self.customChatNamingPrompt = customChatNamingPrompt
        self.selectedChatNamingPromptPackageIdentifier = selectedChatNamingPromptPackageIdentifier
        self.customNodeNamingPrompt = customNodeNamingPrompt
        self.selectedNodeNamingPromptPackageIdentifier = selectedNodeNamingPromptPackageIdentifier
        self.skillsEnabled = skillsEnabled
        self.normalResponseTemperature = normalResponseTemperature
        self.mergeTemperature = mergeTemperature
        self.chatTitleTemperature = chatTitleTemperature
        self.nodeTitleTemperature = nodeTitleTemperature
        self.chatNamingModeRawValue = chatNamingModeRawValue
        self.chatNamingModelIdentifier = chatNamingModelIdentifier
        self.periodicChatNamingEnabled = periodicChatNamingEnabled
        self.periodicChatNamingInterval = periodicChatNamingInterval
        self.autoApprovePeriodicChatRename = autoApprovePeriodicChatRename
        self.resetAutoRenameCountOnToolRename = resetAutoRenameCountOnToolRename
        self.nodeNamingEnabled = nodeNamingEnabled
        self.nodeNamingModelIdentifier = nodeNamingModelIdentifier
        self.mergeModelIdentifier = mergeModelIdentifier
        self.foundationModelIdentifier = foundationModelIdentifier
        self.appleManagedLocalModelIdentifier = appleManagedLocalModelIdentifier
        self.externalLocalEndpoint = externalLocalEndpoint
        self.externalLocalModelIdentifier = externalLocalModelIdentifier
        self.openAIBaseURL = openAIBaseURL
        self.openAIAPIKey = openAIAPIKey
        self.openAIModelIdentifier = openAIModelIdentifier
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        activeSourceRawValue = try container.decode(String.self, forKey: .activeSourceRawValue)
        workshopBaseURL = try container.decodeIfPresent(String.self, forKey: .workshopBaseURL) ?? ""
        preferredAssistantName = try container.decodeIfPresent(String.self, forKey: .preferredAssistantName) ?? ""
        preferredUserName = try container.decodeIfPresent(String.self, forKey: .preferredUserName) ?? ""
        customSystemPrompt = try container.decodeIfPresent(String.self, forKey: .customSystemPrompt) ?? ""
        selectedSystemPromptPackageIdentifier = try container.decodeIfPresent(String.self, forKey: .selectedSystemPromptPackageIdentifier) ?? ""
        customChatNamingPrompt = try container.decodeIfPresent(String.self, forKey: .customChatNamingPrompt) ?? ""
        selectedChatNamingPromptPackageIdentifier = try container.decodeIfPresent(String.self, forKey: .selectedChatNamingPromptPackageIdentifier) ?? ""
        customNodeNamingPrompt = try container.decodeIfPresent(String.self, forKey: .customNodeNamingPrompt) ?? ""
        selectedNodeNamingPromptPackageIdentifier = try container.decodeIfPresent(String.self, forKey: .selectedNodeNamingPromptPackageIdentifier) ?? ""
        skillsEnabled = try container.decodeIfPresent(Bool.self, forKey: .skillsEnabled) ?? true
        normalResponseTemperature = try container.decodeIfPresent(Double.self, forKey: .normalResponseTemperature) ?? 0.3
        mergeTemperature = try container.decodeIfPresent(Double.self, forKey: .mergeTemperature) ?? 0.3
        chatTitleTemperature = try container.decodeIfPresent(Double.self, forKey: .chatTitleTemperature) ?? 0.3
        nodeTitleTemperature = try container.decodeIfPresent(Double.self, forKey: .nodeTitleTemperature) ?? 0.3
        chatNamingModeRawValue = try container.decodeIfPresent(String.self, forKey: .chatNamingModeRawValue) ?? ""
        chatNamingModelIdentifier = try container.decodeIfPresent(String.self, forKey: .chatNamingModelIdentifier) ?? ""
        periodicChatNamingEnabled = try container.decodeIfPresent(Bool.self, forKey: .periodicChatNamingEnabled) ?? false
        periodicChatNamingInterval = try container.decodeIfPresent(Int.self, forKey: .periodicChatNamingInterval) ?? 5
        autoApprovePeriodicChatRename = try container.decodeIfPresent(Bool.self, forKey: .autoApprovePeriodicChatRename) ?? false
        resetAutoRenameCountOnToolRename = try container.decodeIfPresent(Bool.self, forKey: .resetAutoRenameCountOnToolRename) ?? false
        nodeNamingEnabled = try container.decodeIfPresent(Bool.self, forKey: .nodeNamingEnabled) ?? false
        nodeNamingModelIdentifier = try container.decodeIfPresent(String.self, forKey: .nodeNamingModelIdentifier) ?? ""
        mergeModelIdentifier = try container.decodeIfPresent(String.self, forKey: .mergeModelIdentifier) ?? ""
        foundationModelIdentifier = try container.decode(String.self, forKey: .foundationModelIdentifier)
        appleManagedLocalModelIdentifier = try container.decode(String.self, forKey: .appleManagedLocalModelIdentifier)
        externalLocalEndpoint = try container.decode(String.self, forKey: .externalLocalEndpoint)
        externalLocalModelIdentifier = try container.decode(String.self, forKey: .externalLocalModelIdentifier)
        openAIBaseURL = try container.decode(String.self, forKey: .openAIBaseURL)
        openAIAPIKey = try container.decode(String.self, forKey: .openAIAPIKey)
        openAIModelIdentifier = try container.decode(String.self, forKey: .openAIModelIdentifier)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(activeSourceRawValue, forKey: .activeSourceRawValue)
        try container.encode(workshopBaseURL, forKey: .workshopBaseURL)
        try container.encode(preferredAssistantName, forKey: .preferredAssistantName)
        try container.encode(preferredUserName, forKey: .preferredUserName)
        try container.encode(customSystemPrompt, forKey: .customSystemPrompt)
        try container.encode(selectedSystemPromptPackageIdentifier, forKey: .selectedSystemPromptPackageIdentifier)
        try container.encode(customChatNamingPrompt, forKey: .customChatNamingPrompt)
        try container.encode(selectedChatNamingPromptPackageIdentifier, forKey: .selectedChatNamingPromptPackageIdentifier)
        try container.encode(customNodeNamingPrompt, forKey: .customNodeNamingPrompt)
        try container.encode(selectedNodeNamingPromptPackageIdentifier, forKey: .selectedNodeNamingPromptPackageIdentifier)
        try container.encode(skillsEnabled, forKey: .skillsEnabled)
        try container.encode(normalResponseTemperature, forKey: .normalResponseTemperature)
        try container.encode(mergeTemperature, forKey: .mergeTemperature)
        try container.encode(chatTitleTemperature, forKey: .chatTitleTemperature)
        try container.encode(nodeTitleTemperature, forKey: .nodeTitleTemperature)
        try container.encode(chatNamingModeRawValue, forKey: .chatNamingModeRawValue)
        try container.encode(chatNamingModelIdentifier, forKey: .chatNamingModelIdentifier)
        try container.encode(periodicChatNamingEnabled, forKey: .periodicChatNamingEnabled)
        try container.encode(periodicChatNamingInterval, forKey: .periodicChatNamingInterval)
        try container.encode(autoApprovePeriodicChatRename, forKey: .autoApprovePeriodicChatRename)
        try container.encode(resetAutoRenameCountOnToolRename, forKey: .resetAutoRenameCountOnToolRename)
        try container.encode(nodeNamingEnabled, forKey: .nodeNamingEnabled)
        try container.encode(nodeNamingModelIdentifier, forKey: .nodeNamingModelIdentifier)
        try container.encode(mergeModelIdentifier, forKey: .mergeModelIdentifier)
        try container.encode(foundationModelIdentifier, forKey: .foundationModelIdentifier)
        try container.encode(appleManagedLocalModelIdentifier, forKey: .appleManagedLocalModelIdentifier)
        try container.encode(externalLocalEndpoint, forKey: .externalLocalEndpoint)
        try container.encode(externalLocalModelIdentifier, forKey: .externalLocalModelIdentifier)
        try container.encode(openAIBaseURL, forKey: .openAIBaseURL)
        try container.encode(openAIAPIKey, forKey: .openAIAPIKey)
        try container.encode(openAIModelIdentifier, forKey: .openAIModelIdentifier)
    }

}

@MainActor
extension ModelSettingsConfiguration {
    init(_ settings: ModelServiceSettings) {
        activeSourceRawValue = settings.activeSource.rawValue
        workshopBaseURL = settings.workshopBaseURL ?? ""
        preferredAssistantName = settings.preferredAssistantName ?? ""
        preferredUserName = settings.preferredUserName ?? ""
        customSystemPrompt = settings.customSystemPrompt ?? ""
        selectedSystemPromptPackageIdentifier = settings.selectedSystemPromptPackageIdentifier ?? ""
        customChatNamingPrompt = settings.customChatNamingPrompt ?? ""
        selectedChatNamingPromptPackageIdentifier = settings.selectedChatNamingPromptPackageIdentifier ?? ""
        customNodeNamingPrompt = settings.customNodeNamingPrompt ?? ""
        selectedNodeNamingPromptPackageIdentifier = settings.selectedNodeNamingPromptPackageIdentifier ?? ""
        skillsEnabled = settings.skillsEnabled ?? true
        normalResponseTemperature = settings.normalResponseTemperature ?? 0.3
        mergeTemperature = settings.mergeTemperature ?? 0.3
        chatTitleTemperature = settings.chatTitleTemperature ?? 0.3
        nodeTitleTemperature = settings.nodeTitleTemperature ?? 0.3
        chatNamingModeRawValue = settings.chatNamingModeRawValue ?? ""
        chatNamingModelIdentifier = settings.chatNamingModelIdentifier ?? ""
        periodicChatNamingEnabled = settings.periodicChatNamingEnabled ?? false
        periodicChatNamingInterval = settings.periodicChatNamingInterval ?? 5
        autoApprovePeriodicChatRename = settings.autoApprovePeriodicChatRename ?? false
        resetAutoRenameCountOnToolRename = settings.resetAutoRenameCountOnToolRename ?? false
        nodeNamingEnabled = settings.nodeNamingEnabled ?? false
        nodeNamingModelIdentifier = settings.nodeNamingModelIdentifier ?? ""
        mergeModelIdentifier = settings.mergeModelIdentifier ?? ""
        foundationModelIdentifier = settings.foundationModelIdentifier
        appleManagedLocalModelIdentifier = settings.appleManagedLocalModelIdentifier
        externalLocalEndpoint = settings.externalLocalEndpoint
        externalLocalModelIdentifier = settings.externalLocalModelIdentifier
        openAIBaseURL = settings.openAIBaseURL
        openAIAPIKey = settings.openAIAPIKey
        openAIModelIdentifier = settings.openAIModelIdentifier
    }

    func apply(to settings: ModelServiceSettings) {
        settings.activeSource = ModelServiceSource(rawValue: activeSourceRawValue) ?? .openAICompatibleHTTP
        settings.workshopBaseURL = workshopBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : workshopBaseURL
        settings.preferredAssistantName = preferredAssistantName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : preferredAssistantName
        settings.preferredUserName = preferredUserName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : preferredUserName
        settings.customSystemPrompt = customSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : customSystemPrompt
        settings.selectedSystemPromptPackageIdentifier = selectedSystemPromptPackageIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : selectedSystemPromptPackageIdentifier
        settings.customChatNamingPrompt = customChatNamingPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : customChatNamingPrompt
        settings.selectedChatNamingPromptPackageIdentifier = selectedChatNamingPromptPackageIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : selectedChatNamingPromptPackageIdentifier
        settings.customNodeNamingPrompt = customNodeNamingPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : customNodeNamingPrompt
        settings.selectedNodeNamingPromptPackageIdentifier = selectedNodeNamingPromptPackageIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : selectedNodeNamingPromptPackageIdentifier
        settings.skillsEnabled = skillsEnabled
        settings.normalResponseTemperature = normalResponseTemperature
        settings.mergeTemperature = mergeTemperature
        settings.chatTitleTemperature = chatTitleTemperature
        settings.nodeTitleTemperature = nodeTitleTemperature
        settings.chatNamingModeRawValue = chatNamingModeRawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : chatNamingModeRawValue
        settings.chatNamingModelIdentifier = chatNamingModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : chatNamingModelIdentifier
        settings.periodicChatNamingEnabled = periodicChatNamingEnabled
        settings.periodicChatNamingInterval = periodicChatNamingInterval
        settings.autoApprovePeriodicChatRename = autoApprovePeriodicChatRename
        settings.resetAutoRenameCountOnToolRename = resetAutoRenameCountOnToolRename
        settings.nodeNamingEnabled = nodeNamingEnabled
        settings.nodeNamingModelIdentifier = nodeNamingModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : nodeNamingModelIdentifier
        settings.mergeModelIdentifier = mergeModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : mergeModelIdentifier
        settings.foundationModelIdentifier = foundationModelIdentifier
        settings.appleManagedLocalModelIdentifier = appleManagedLocalModelIdentifier
        settings.externalLocalEndpoint = externalLocalEndpoint
        settings.externalLocalModelIdentifier = externalLocalModelIdentifier
        settings.openAIBaseURL = openAIBaseURL
        settings.openAIAPIKey = openAIAPIKey
        settings.openAIModelIdentifier = openAIModelIdentifier
    }
}

enum ICloudDriveSyncError: LocalizedError {
    case notConfigured(bundleIdentifier: String?)
    case unavailable
    case containerResolutionFailed(bundleIdentifier: String?, candidates: [String], tokenAvailable: Bool)

    var errorDescription: String? {
        switch self {
        case .notConfigured(let bundleIdentifier):
            let bundleLabel = bundleIdentifier ?? "unknown-bundle"
            return "iCloud storage is enabled, but no ubiquity container is configured for \(bundleLabel)."
        case .unavailable:
            return "iCloud Drive is unavailable."
        case .containerResolutionFailed(let bundleIdentifier, let candidates, let tokenAvailable):
            let bundleLabel = bundleIdentifier ?? "unknown-bundle"
            let candidatesLabel = candidates.isEmpty ? "none" : candidates.joined(separator: ", ")
            return "Unable to open the iCloud Drive container for \(bundleLabel). tokenAvailable=\(tokenAvailable), candidates=\(candidatesLabel)"
        }
    }
}
