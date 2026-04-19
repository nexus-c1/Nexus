import Foundation
import SwiftData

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
    var listDirectoryToolEnabled: Bool?
    var findFilesToolEnabled: Bool?
    var findTextInFilesToolEnabled: Bool?
    var readFileToolEnabled: Bool?
    var createFolderToolEnabled: Bool?
    var createFileToolEnabled: Bool?
    var editFileToolEnabled: Bool?
    var replaceStringToolEnabled: Bool?
    var applyPatchToolEnabled: Bool?
    var visionEnabled: Bool?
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
    var projectFileReadDefaultLineLimit: Int?
    var projectFileReadMaxCharacterLimit: Int?
    var projectFileSearchDefaultResultLimit: Int?
    var projectFileDirectoryDefaultResultLimit: Int?
    var markdownPDFPaperSizeRawValue: String?
    var markdownPDFTopMarginPoints: Int?
    var markdownPDFLeftMarginPoints: Int?
    var markdownPDFRightMarginPoints: Int?
    var markdownPDFBottomMarginPoints: Int?
    var markdownPDFBaseFontSizePoints: Int?
    var markdownPDFPageNumberEnabled: Bool?
    var markdownPDFPageNumberFontSizePoints: Int?
    var markdownPDFPageNumberHorizontalOffsetPoints: Int?
    var markdownPDFPageNumberVerticalOffsetPoints: Int?
    var markdownPDFPageBorderEnabled: Bool?
    var markdownPDFPageBorderWidthPoints: Int?
    var markdownPDFPageBorderInsetPoints: Int?
    var markdownPDFLineHeightPercent: Int?
    var markdownPDFParagraphSpacingPoints: Int?
    var markdownPDFCodeBlockFontSizePoints: Int?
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
    var accuracyDetectionEnabled: Bool?
    var accuracyAutoRetryEnabled: Bool?
    var accuracyRetryThresholdPercent: Int?
    var violenceDetectionEnabled: Bool?
    var violenceAutoRetryEnabled: Bool?
    var violenceRetryThresholdPercent: Int?
    var responseRatingModelIdentifier: String?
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
        listDirectoryToolEnabled: Bool? = nil,
        findFilesToolEnabled: Bool? = nil,
        findTextInFilesToolEnabled: Bool? = nil,
        readFileToolEnabled: Bool? = nil,
        createFolderToolEnabled: Bool? = nil,
        createFileToolEnabled: Bool? = nil,
        editFileToolEnabled: Bool? = nil,
        replaceStringToolEnabled: Bool? = nil,
        applyPatchToolEnabled: Bool? = nil,
        visionEnabled: Bool? = nil,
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
        projectFileReadDefaultLineLimit: Int? = nil,
        projectFileReadMaxCharacterLimit: Int? = nil,
        projectFileSearchDefaultResultLimit: Int? = nil,
        projectFileDirectoryDefaultResultLimit: Int? = nil,
        markdownPDFPaperSizeRawValue: String? = nil,
        markdownPDFTopMarginPoints: Int? = nil,
        markdownPDFLeftMarginPoints: Int? = nil,
        markdownPDFRightMarginPoints: Int? = nil,
        markdownPDFBottomMarginPoints: Int? = nil,
        markdownPDFBaseFontSizePoints: Int? = nil,
        markdownPDFPageNumberEnabled: Bool? = nil,
        markdownPDFPageNumberFontSizePoints: Int? = nil,
        markdownPDFPageNumberHorizontalOffsetPoints: Int? = nil,
        markdownPDFPageNumberVerticalOffsetPoints: Int? = nil,
        markdownPDFPageBorderEnabled: Bool? = nil,
        markdownPDFPageBorderWidthPoints: Int? = nil,
        markdownPDFPageBorderInsetPoints: Int? = nil,
        markdownPDFLineHeightPercent: Int? = nil,
        markdownPDFParagraphSpacingPoints: Int? = nil,
        markdownPDFCodeBlockFontSizePoints: Int? = nil,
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
        accuracyDetectionEnabled: Bool? = nil,
        accuracyAutoRetryEnabled: Bool? = nil,
        accuracyRetryThresholdPercent: Int? = nil,
        violenceDetectionEnabled: Bool? = nil,
        violenceAutoRetryEnabled: Bool? = nil,
        violenceRetryThresholdPercent: Int? = nil,
        responseRatingModelIdentifier: String? = nil,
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
        self.listDirectoryToolEnabled = listDirectoryToolEnabled
        self.findFilesToolEnabled = findFilesToolEnabled
        self.findTextInFilesToolEnabled = findTextInFilesToolEnabled
        self.readFileToolEnabled = readFileToolEnabled
        self.createFolderToolEnabled = createFolderToolEnabled
        self.createFileToolEnabled = createFileToolEnabled
        self.editFileToolEnabled = editFileToolEnabled
        self.replaceStringToolEnabled = replaceStringToolEnabled
        self.applyPatchToolEnabled = applyPatchToolEnabled
        self.visionEnabled = visionEnabled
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
        self.projectFileReadDefaultLineLimit = projectFileReadDefaultLineLimit
        self.projectFileReadMaxCharacterLimit = projectFileReadMaxCharacterLimit
        self.projectFileSearchDefaultResultLimit = projectFileSearchDefaultResultLimit
        self.projectFileDirectoryDefaultResultLimit = projectFileDirectoryDefaultResultLimit
        self.markdownPDFPaperSizeRawValue = markdownPDFPaperSizeRawValue
        self.markdownPDFTopMarginPoints = markdownPDFTopMarginPoints
        self.markdownPDFLeftMarginPoints = markdownPDFLeftMarginPoints
        self.markdownPDFRightMarginPoints = markdownPDFRightMarginPoints
        self.markdownPDFBottomMarginPoints = markdownPDFBottomMarginPoints
        self.markdownPDFBaseFontSizePoints = markdownPDFBaseFontSizePoints
        self.markdownPDFPageNumberEnabled = markdownPDFPageNumberEnabled
        self.markdownPDFPageNumberFontSizePoints = markdownPDFPageNumberFontSizePoints
        self.markdownPDFPageNumberHorizontalOffsetPoints = markdownPDFPageNumberHorizontalOffsetPoints
        self.markdownPDFPageNumberVerticalOffsetPoints = markdownPDFPageNumberVerticalOffsetPoints
        self.markdownPDFPageBorderEnabled = markdownPDFPageBorderEnabled
        self.markdownPDFPageBorderWidthPoints = markdownPDFPageBorderWidthPoints
        self.markdownPDFPageBorderInsetPoints = markdownPDFPageBorderInsetPoints
        self.markdownPDFLineHeightPercent = markdownPDFLineHeightPercent
        self.markdownPDFParagraphSpacingPoints = markdownPDFParagraphSpacingPoints
        self.markdownPDFCodeBlockFontSizePoints = markdownPDFCodeBlockFontSizePoints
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
        self.accuracyDetectionEnabled = accuracyDetectionEnabled
        self.accuracyAutoRetryEnabled = accuracyAutoRetryEnabled
        self.accuracyRetryThresholdPercent = accuracyRetryThresholdPercent
        self.violenceDetectionEnabled = violenceDetectionEnabled
        self.violenceAutoRetryEnabled = violenceAutoRetryEnabled
        self.violenceRetryThresholdPercent = violenceRetryThresholdPercent
        self.responseRatingModelIdentifier = responseRatingModelIdentifier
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

    var activeSource: ModelServiceSource {
        get { ModelServiceSource(rawValue: activeSourceRawValue) ?? .openAICompatibleHTTP }
        set { activeSourceRawValue = newValue.rawValue }
    }

    static let defaultSingletonID = "default-model-service-settings"
}
