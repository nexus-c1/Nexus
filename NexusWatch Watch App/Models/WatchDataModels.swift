import Foundation
import SwiftData

@Model
final class Project {
    var id: UUID = UUID()
    var title: String = ""
    var slug: String = ""
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var archived: Bool = false
    var storageDomainRawValue: String = ProjectStorageDomain.localWorkspace.rawValue
    var workspaceFolderName: String = ""
    var workspaceRootPath: String = ""
    var summaryFileName: String = "summary.md"
    var memoryFileName: String = "memory.md"
    var allowsSystemMemoryContext: Bool = true

    init(
        id: UUID = UUID(),
        title: String,
        slug: String,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        archived: Bool = false,
        storageDomain: ProjectStorageDomain,
        workspaceFolderName: String,
        workspaceRootPath: String,
        summaryFileName: String = "summary.md",
        memoryFileName: String = "memory.md",
        allowsSystemMemoryContext: Bool = true
    ) {
        self.id = id
        self.title = title
        self.slug = slug
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.archived = archived
        storageDomainRawValue = storageDomain.rawValue
        self.workspaceFolderName = workspaceFolderName
        self.workspaceRootPath = workspaceRootPath
        self.summaryFileName = summaryFileName
        self.memoryFileName = memoryFileName
        self.allowsSystemMemoryContext = allowsSystemMemoryContext
    }

    var storageDomain: ProjectStorageDomain {
        get { ProjectStorageDomain(rawValue: storageDomainRawValue) ?? .localWorkspace }
        set { storageDomainRawValue = newValue.rawValue }
    }
}

@Model
final class Conversation {
    var id: UUID = UUID()
    var projectID: UUID?
    var title: String = ""
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var primaryBranchID: UUID?
    var lastSummaryID: UUID?
    var archived: Bool = false
    var pinned: Bool = false
    var schemaVersion: Int = 1
    var autoRenameTurnCount: Int?

    init(
        id: UUID = UUID(),
        projectID: UUID? = nil,
        title: String,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        primaryBranchID: UUID? = nil,
        lastSummaryID: UUID? = nil,
        archived: Bool = false,
        pinned: Bool = false,
        schemaVersion: Int = 1,
        autoRenameTurnCount: Int? = nil
    ) {
        self.id = id
        self.projectID = projectID
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.primaryBranchID = primaryBranchID
        self.lastSummaryID = lastSummaryID
        self.archived = archived
        self.pinned = pinned
        self.schemaVersion = schemaVersion
        self.autoRenameTurnCount = autoRenameTurnCount
    }
}

@Model
final class Branch {
    var id: UUID = UUID()
    var conversationID: UUID = UUID()
    var rootTurnID: UUID?
    var headTurnID: UUID?
    var parentBranchID: UUID?
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var typeRawValue: String = WatchBranchType.normal.rawValue
    var isPrimary: Bool = false
    var displayName: String = ""

    init(
        id: UUID = UUID(),
        conversationID: UUID,
        rootTurnID: UUID? = nil,
        headTurnID: UUID? = nil,
        parentBranchID: UUID? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        type: WatchBranchType = .normal,
        isPrimary: Bool = false,
        displayName: String
    ) {
        self.id = id
        self.conversationID = conversationID
        self.rootTurnID = rootTurnID
        self.headTurnID = headTurnID
        self.parentBranchID = parentBranchID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        typeRawValue = type.rawValue
        self.isPrimary = isPrimary
        self.displayName = displayName
    }

    var type: WatchBranchType {
        get { WatchBranchType(rawValue: typeRawValue) ?? .normal }
        set { typeRawValue = newValue.rawValue }
    }
}

@Model
final class Turn {
    var id: UUID = UUID()
    var conversationID: UUID = UUID()
    var branchID: UUID = UUID()
    var parentTurnID: UUID?
    var roleRawValue: String = WatchTurnRole.user.rawValue
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var deviceID: String = ""
    var statusRawValue: String = WatchTurnStatus.complete.rawValue
    var contentPreview: String = ""
    var generationRunID: UUID?
    var summaryCheckpointID: UUID?

    init(
        id: UUID = UUID(),
        conversationID: UUID,
        branchID: UUID,
        parentTurnID: UUID? = nil,
        role: WatchTurnRole,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        deviceID: String,
        status: WatchTurnStatus = .complete,
        contentPreview: String,
        generationRunID: UUID? = nil,
        summaryCheckpointID: UUID? = nil
    ) {
        self.id = id
        self.conversationID = conversationID
        self.branchID = branchID
        self.parentTurnID = parentTurnID
        roleRawValue = role.rawValue
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deviceID = deviceID
        statusRawValue = status.rawValue
        self.contentPreview = contentPreview
        self.generationRunID = generationRunID
        self.summaryCheckpointID = summaryCheckpointID
    }

    var role: WatchTurnRole {
        get { WatchTurnRole(rawValue: roleRawValue) ?? .user }
        set { roleRawValue = newValue.rawValue }
    }

    var status: WatchTurnStatus {
        get { WatchTurnStatus(rawValue: statusRawValue) ?? .complete }
        set { statusRawValue = newValue.rawValue }
    }
}

@Model
final class MessagePart {
    var id: UUID = UUID()
    var turnID: UUID = UUID()
    var ordinal: Int = 0
    var partTypeRawValue: String = WatchMessagePartType.text.rawValue
    var text: String?
    var blobRef: String?
    var metadataJSON: Data?

    init(
        id: UUID = UUID(),
        turnID: UUID,
        ordinal: Int,
        partType: WatchMessagePartType = .text,
        text: String? = nil,
        blobRef: String? = nil,
        metadataJSON: Data? = nil
    ) {
        self.id = id
        self.turnID = turnID
        self.ordinal = ordinal
        partTypeRawValue = partType.rawValue
        self.text = text
        self.blobRef = blobRef
        self.metadataJSON = metadataJSON
    }

    var partType: WatchMessagePartType {
        get { WatchMessagePartType(rawValue: partTypeRawValue) ?? .text }
        set { partTypeRawValue = newValue.rawValue }
    }
}

@Model
final class ModelServiceSettings {
    var singletonID: String = "default-model-service-settings"
    var activeSourceRawValue: String = ModelServiceSource.openAICompatibleHTTP.rawValue
    var workshopBaseURL: String?
    var preferredAssistantName: String?
    var preferredUserName: String?
    var customSystemPrompt: String?
    var selectedSystemPromptPackageIdentifier: String?
    var customChatNamingPrompt: String?
    var selectedChatNamingPromptPackageIdentifier: String?
    var customNodeNamingPrompt: String?
    var selectedNodeNamingPromptPackageIdentifier: String?
    var skillsEnabled: Bool?
    var toolsEnabled: Bool?
    var currentDateTimeToolEnabled: Bool?
    var currentLocationToolEnabled: Bool?
    var deviceStatusToolEnabled: Bool?
    var projectContextToolEnabled: Bool?
    var memoryToolEnabled: Bool?
    var workspaceBrowserToolEnabled: Bool?
    var workspaceFileLinkToolEnabled: Bool?
    var renderMarkdownPDFToolEnabled: Bool?
    var searchConversationToolEnabled: Bool?
    var conversationContextToolEnabled: Bool?
    var renameConversationTitleToolEnabled: Bool?
    var webRequestToolEnabled: Bool?
    var execBashCommandToolEnabled: Bool?
    var localShellRuntimeToolEnabled: Bool?
    var appleRemindersToolEnabled: Bool?
    var appleCalendarToolEnabled: Bool?
    var appleWalletToolEnabled: Bool?
    var divingFishMaimaiToolEnabled: Bool?
    var conversationSearchDefaultLimit: Int?
    var projectContextDefaultFileLimit: Int?
    var projectContextDefaultConversationLimit: Int?
    var projectContextIncludeSummaryByDefault: Bool?
    var automaticContextEnabled: Bool?
    var automaticContextMaxCharacters: Int?
    var automaticContextMemoryEntryLimit: Int?
    var automaticContextMemoryEntryCharacterLimit: Int?
    var automaticContextProjectSummaryCharacterLimit: Int?
    var automaticTranscriptCompactionEnabled: Bool?
    var automaticTranscriptRecentTurnLimit: Int?
    var automaticTranscriptTurnCharacterLimit: Int?
    var conversationContextDefaultTurnCount: Int?
    var webRequestTimeoutSeconds: Int?
    var webRequestMaxResponseCharacters: Int?
    var localShellRuntimeTimeoutSeconds: Int?
    var localShellRuntimeMaxOutputCharacters: Int?
    var localShellRuntimeDefaultWorkingDirectory: String?
    var localShellRuntimeStorageLocationRawValue: String?
    var deviceStatusIncludeGeneralSection: Bool?
    var deviceStatusIncludePowerSection: Bool?
    var deviceStatusIncludeDisplaySection: Bool?
    var deviceStatusIncludeAudioSection: Bool?
    var deviceStatusIncludeStorageSection: Bool?
    var deviceStatusIncludeLocaleSection: Bool?
    var appleRemindersAccessModeRawValue: String?
    var appleRemindersAllowedGroupIdentifiersRawValue: String?
    var appleCalendarAccessModeRawValue: String?
    var appleCalendarAllowedGroupIdentifiersRawValue: String?
    var appleWalletAccessModeRawValue: String?
    var appleWalletAllowedTemplateIdentifiersRawValue: String?
    var divingFishMaimaiUsername: String?
    var walletPassTypeIdentifier: String?
    var walletTeamIdentifier: String?
    var walletOrganizationName: String?
    var walletSignerDisplayName: String?
    var walletWWDRDisplayName: String?
    var normalResponseModelIdentifier: String?
    var normalResponseTemperature: Double?
    var mergeTemperature: Double?
    var chatTitleTemperature: Double?
    var nodeTitleTemperature: Double?
    var chatNamingModeRawValue: String?
    var chatNamingModelIdentifier: String?
    var periodicChatNamingEnabled: Bool?
    var periodicChatNamingInterval: Int?
    var autoApprovePeriodicChatRename: Bool?
    var resetAutoRenameCountOnToolRename: Bool?
    var nodeNamingEnabled: Bool?
    var nodeNamingModelIdentifier: String?
    var mergeModelIdentifier: String?
    var foundationModelIdentifier: String = "apple.foundation.default"
    var appleManagedLocalModelIdentifier: String = ""
    var externalLocalEndpoint: String = ""
    var externalLocalModelIdentifier: String = ""
    var openAIBaseURL: String = "https://api.openai.com/v1/"
    var openAIAPIKey: String = ""
    var openAIModelIdentifier: String = "gpt-4o"
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
        singletonID: String = "default-model-service-settings",
        activeSource: ModelServiceSource = .openAICompatibleHTTP,
        workshopBaseURL: String? = nil,
        preferredAssistantName: String? = nil,
        preferredUserName: String? = nil,
        customSystemPrompt: String? = nil,
        selectedSystemPromptPackageIdentifier: String? = nil,
        customChatNamingPrompt: String? = nil,
        selectedChatNamingPromptPackageIdentifier: String? = nil,
        customNodeNamingPrompt: String? = nil,
        selectedNodeNamingPromptPackageIdentifier: String? = nil,
        skillsEnabled: Bool? = nil,
        toolsEnabled: Bool? = nil,
        currentDateTimeToolEnabled: Bool? = nil,
        currentLocationToolEnabled: Bool? = nil,
        deviceStatusToolEnabled: Bool? = nil,
        projectContextToolEnabled: Bool? = nil,
        memoryToolEnabled: Bool? = nil,
        workspaceBrowserToolEnabled: Bool? = nil,
        workspaceFileLinkToolEnabled: Bool? = nil,
        renderMarkdownPDFToolEnabled: Bool? = nil,
        searchConversationToolEnabled: Bool? = nil,
        conversationContextToolEnabled: Bool? = nil,
        renameConversationTitleToolEnabled: Bool? = nil,
        webRequestToolEnabled: Bool? = nil,
        execBashCommandToolEnabled: Bool? = nil,
        localShellRuntimeToolEnabled: Bool? = nil,
        appleRemindersToolEnabled: Bool? = nil,
        appleCalendarToolEnabled: Bool? = nil,
        appleWalletToolEnabled: Bool? = nil,
        divingFishMaimaiToolEnabled: Bool? = nil,
        conversationSearchDefaultLimit: Int? = nil,
        projectContextDefaultFileLimit: Int? = nil,
        projectContextDefaultConversationLimit: Int? = nil,
        projectContextIncludeSummaryByDefault: Bool? = nil,
        automaticContextEnabled: Bool? = nil,
        automaticContextMaxCharacters: Int? = nil,
        automaticContextMemoryEntryLimit: Int? = nil,
        automaticContextMemoryEntryCharacterLimit: Int? = nil,
        automaticContextProjectSummaryCharacterLimit: Int? = nil,
        automaticTranscriptCompactionEnabled: Bool? = nil,
        automaticTranscriptRecentTurnLimit: Int? = nil,
        automaticTranscriptTurnCharacterLimit: Int? = nil,
        conversationContextDefaultTurnCount: Int? = nil,
        webRequestTimeoutSeconds: Int? = nil,
        webRequestMaxResponseCharacters: Int? = nil,
        localShellRuntimeTimeoutSeconds: Int? = nil,
        localShellRuntimeMaxOutputCharacters: Int? = nil,
        localShellRuntimeDefaultWorkingDirectory: String? = nil,
        localShellRuntimeStorageLocationRawValue: String? = nil,
        deviceStatusIncludeGeneralSection: Bool? = nil,
        deviceStatusIncludePowerSection: Bool? = nil,
        deviceStatusIncludeDisplaySection: Bool? = nil,
        deviceStatusIncludeAudioSection: Bool? = nil,
        deviceStatusIncludeStorageSection: Bool? = nil,
        deviceStatusIncludeLocaleSection: Bool? = nil,
        appleRemindersAccessModeRawValue: String? = nil,
        appleRemindersAllowedGroupIdentifiersRawValue: String? = nil,
        appleCalendarAccessModeRawValue: String? = nil,
        appleCalendarAllowedGroupIdentifiersRawValue: String? = nil,
        appleWalletAccessModeRawValue: String? = nil,
        appleWalletAllowedTemplateIdentifiersRawValue: String? = nil,
        divingFishMaimaiUsername: String? = nil,
        walletPassTypeIdentifier: String? = nil,
        walletTeamIdentifier: String? = nil,
        walletOrganizationName: String? = nil,
        walletSignerDisplayName: String? = nil,
        walletWWDRDisplayName: String? = nil,
        normalResponseModelIdentifier: String? = nil,
        normalResponseTemperature: Double? = nil,
        mergeTemperature: Double? = nil,
        chatTitleTemperature: Double? = nil,
        nodeTitleTemperature: Double? = nil,
        chatNamingModeRawValue: String? = nil,
        chatNamingModelIdentifier: String? = nil,
        periodicChatNamingEnabled: Bool? = nil,
        periodicChatNamingInterval: Int? = nil,
        autoApprovePeriodicChatRename: Bool? = nil,
        resetAutoRenameCountOnToolRename: Bool? = nil,
        nodeNamingEnabled: Bool? = nil,
        nodeNamingModelIdentifier: String? = nil,
        mergeModelIdentifier: String? = nil,
        foundationModelIdentifier: String = "apple.foundation.default",
        appleManagedLocalModelIdentifier: String = "",
        externalLocalEndpoint: String = "",
        externalLocalModelIdentifier: String = "",
        openAIBaseURL: String = "https://api.openai.com/v1/",
        openAIAPIKey: String = "",
        openAIModelIdentifier: String = "gpt-4o",
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.singletonID = singletonID
        activeSourceRawValue = activeSource.rawValue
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
        self.toolsEnabled = toolsEnabled
        self.currentDateTimeToolEnabled = currentDateTimeToolEnabled
        self.currentLocationToolEnabled = currentLocationToolEnabled
        self.deviceStatusToolEnabled = deviceStatusToolEnabled
        self.projectContextToolEnabled = projectContextToolEnabled
        self.memoryToolEnabled = memoryToolEnabled
        self.workspaceBrowserToolEnabled = workspaceBrowserToolEnabled
        self.workspaceFileLinkToolEnabled = workspaceFileLinkToolEnabled
        self.renderMarkdownPDFToolEnabled = renderMarkdownPDFToolEnabled
        self.searchConversationToolEnabled = searchConversationToolEnabled
        self.conversationContextToolEnabled = conversationContextToolEnabled
        self.renameConversationTitleToolEnabled = renameConversationTitleToolEnabled
        self.webRequestToolEnabled = webRequestToolEnabled
        self.execBashCommandToolEnabled = execBashCommandToolEnabled
        self.localShellRuntimeToolEnabled = localShellRuntimeToolEnabled
        self.appleRemindersToolEnabled = appleRemindersToolEnabled
        self.appleCalendarToolEnabled = appleCalendarToolEnabled
        self.appleWalletToolEnabled = appleWalletToolEnabled
        self.divingFishMaimaiToolEnabled = divingFishMaimaiToolEnabled
        self.conversationSearchDefaultLimit = conversationSearchDefaultLimit
        self.projectContextDefaultFileLimit = projectContextDefaultFileLimit
        self.projectContextDefaultConversationLimit = projectContextDefaultConversationLimit
        self.projectContextIncludeSummaryByDefault = projectContextIncludeSummaryByDefault
        self.automaticContextEnabled = automaticContextEnabled
        self.automaticContextMaxCharacters = automaticContextMaxCharacters
        self.automaticContextMemoryEntryLimit = automaticContextMemoryEntryLimit
        self.automaticContextMemoryEntryCharacterLimit = automaticContextMemoryEntryCharacterLimit
        self.automaticContextProjectSummaryCharacterLimit = automaticContextProjectSummaryCharacterLimit
        self.automaticTranscriptCompactionEnabled = automaticTranscriptCompactionEnabled
        self.automaticTranscriptRecentTurnLimit = automaticTranscriptRecentTurnLimit
        self.automaticTranscriptTurnCharacterLimit = automaticTranscriptTurnCharacterLimit
        self.conversationContextDefaultTurnCount = conversationContextDefaultTurnCount
        self.webRequestTimeoutSeconds = webRequestTimeoutSeconds
        self.webRequestMaxResponseCharacters = webRequestMaxResponseCharacters
        self.localShellRuntimeTimeoutSeconds = localShellRuntimeTimeoutSeconds
        self.localShellRuntimeMaxOutputCharacters = localShellRuntimeMaxOutputCharacters
        self.localShellRuntimeDefaultWorkingDirectory = localShellRuntimeDefaultWorkingDirectory
        self.localShellRuntimeStorageLocationRawValue = localShellRuntimeStorageLocationRawValue
        self.deviceStatusIncludeGeneralSection = deviceStatusIncludeGeneralSection
        self.deviceStatusIncludePowerSection = deviceStatusIncludePowerSection
        self.deviceStatusIncludeDisplaySection = deviceStatusIncludeDisplaySection
        self.deviceStatusIncludeAudioSection = deviceStatusIncludeAudioSection
        self.deviceStatusIncludeStorageSection = deviceStatusIncludeStorageSection
        self.deviceStatusIncludeLocaleSection = deviceStatusIncludeLocaleSection
        self.appleRemindersAccessModeRawValue = appleRemindersAccessModeRawValue
        self.appleRemindersAllowedGroupIdentifiersRawValue = appleRemindersAllowedGroupIdentifiersRawValue
        self.appleCalendarAccessModeRawValue = appleCalendarAccessModeRawValue
        self.appleCalendarAllowedGroupIdentifiersRawValue = appleCalendarAllowedGroupIdentifiersRawValue
        self.appleWalletAccessModeRawValue = appleWalletAccessModeRawValue
        self.appleWalletAllowedTemplateIdentifiersRawValue = appleWalletAllowedTemplateIdentifiersRawValue
        self.divingFishMaimaiUsername = divingFishMaimaiUsername
        self.walletPassTypeIdentifier = walletPassTypeIdentifier
        self.walletTeamIdentifier = walletTeamIdentifier
        self.walletOrganizationName = walletOrganizationName
        self.walletSignerDisplayName = walletSignerDisplayName
        self.walletWWDRDisplayName = walletWWDRDisplayName
        self.normalResponseModelIdentifier = normalResponseModelIdentifier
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
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    static let defaultSingletonID = "default-model-service-settings"

    var activeSource: ModelServiceSource {
        get { ModelServiceSource(rawValue: activeSourceRawValue) ?? .openAICompatibleHTTP }
        set { activeSourceRawValue = newValue.rawValue }
    }
}
