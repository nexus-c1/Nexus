import SwiftUI
import SwiftData
import Combine
#if os(iOS) && canImport(WatchConnectivity) && !targetEnvironment(macCatalyst)
import WatchConnectivity
#endif
#if os(macOS)
import AppKit
#endif

#if os(iOS) && canImport(WatchConnectivity) && !targetEnvironment(macCatalyst)
private struct WatchCompanionSettingsSnapshot: Codable, Sendable {
    let updatedAt: Date
    let activeSourceRawValue: String
    let workshopBaseURL: String
    let preferredAssistantName: String
    let preferredUserName: String
    let customSystemPrompt: String
    let selectedSystemPromptPackageIdentifier: String
    let customChatNamingPrompt: String
    let selectedChatNamingPromptPackageIdentifier: String
    let customNodeNamingPrompt: String
    let selectedNodeNamingPromptPackageIdentifier: String
    let skillsEnabled: Bool?
    let toolsEnabled: Bool?
    let currentDateTimeToolEnabled: Bool?
    let currentLocationToolEnabled: Bool?
    let deviceStatusToolEnabled: Bool?
    let memoryToolEnabled: Bool?
    let projectContextToolEnabled: Bool?
    let workspaceBrowserToolEnabled: Bool?
    let workspaceFileLinkToolEnabled: Bool?
    let searchConversationToolEnabled: Bool?
    let conversationContextToolEnabled: Bool?
    let renameConversationTitleToolEnabled: Bool?
    let webRequestToolEnabled: Bool?
    let appleRemindersToolEnabled: Bool?
    let appleCalendarToolEnabled: Bool?
    let appleWalletToolEnabled: Bool?
    let divingFishMaimaiToolEnabled: Bool?
    let listDirectoryToolEnabled: Bool?
    let findFilesToolEnabled: Bool?
    let findTextInFilesToolEnabled: Bool?
    let readFileToolEnabled: Bool?
    let createFolderToolEnabled: Bool?
    let createFileToolEnabled: Bool?
    let editFileToolEnabled: Bool?
    let replaceStringToolEnabled: Bool?
    let applyPatchToolEnabled: Bool?
    let conversationSearchDefaultLimit: Int?
    let projectContextDefaultFileLimit: Int?
    let projectContextDefaultConversationLimit: Int?
    let projectFileReadDefaultLineLimit: Int?
    let projectFileReadMaxCharacterLimit: Int?
    let projectFileSearchDefaultResultLimit: Int?
    let projectFileDirectoryDefaultResultLimit: Int?
    let projectContextIncludeSummaryByDefault: Bool?
    let automaticContextEnabled: Bool
    let automaticContextMaxCharacters: Int
    let automaticContextMemoryEntryLimit: Int
    let automaticContextMemoryEntryCharacterLimit: Int
    let automaticContextProjectSummaryCharacterLimit: Int
    let automaticTranscriptCompactionEnabled: Bool
    let automaticTranscriptRecentTurnLimit: Int
    let automaticTranscriptTurnCharacterLimit: Int
    let conversationContextDefaultTurnCount: Int
    let webRequestTimeoutSeconds: Int
    let webRequestMaxResponseCharacters: Int
    let deviceStatusIncludeGeneralSection: Bool
    let deviceStatusIncludePowerSection: Bool
    let deviceStatusIncludeDisplaySection: Bool
    let deviceStatusIncludeAudioSection: Bool
    let deviceStatusIncludeStorageSection: Bool
    let deviceStatusIncludeLocaleSection: Bool
    let normalResponseModelIdentifier: String
    let normalResponseTemperature: Double
    let mergeTemperature: Double
    let chatTitleTemperature: Double
    let nodeTitleTemperature: Double
    let chatNamingModeRawValue: String
    let chatNamingModelIdentifier: String
    let periodicChatNamingEnabled: Bool
    let periodicChatNamingInterval: Int
    let autoApprovePeriodicChatRename: Bool
    let resetAutoRenameCountOnToolRename: Bool
    let nodeNamingEnabled: Bool
    let nodeNamingModelIdentifier: String
    let mergeModelIdentifier: String
    let foundationModelIdentifier: String
    let appleManagedLocalModelIdentifier: String
    let externalLocalEndpoint: String
    let externalLocalModelIdentifier: String
    let openAIBaseURL: String
    let openAIAPIKey: String
    let openAIModelIdentifier: String

    init(settings: ModelServiceSettings) {
        updatedAt = settings.updatedAt
        activeSourceRawValue = settings.activeSourceRawValue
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
        toolsEnabled = settings.toolsEnabled ?? true
        currentDateTimeToolEnabled = settings.currentDateTimeToolEnabled ?? true
        currentLocationToolEnabled = settings.currentLocationToolEnabled ?? false
        deviceStatusToolEnabled = settings.deviceStatusToolEnabled ?? false
        memoryToolEnabled = settings.memoryToolEnabled ?? false
        projectContextToolEnabled = settings.projectContextToolEnabled ?? true
        workspaceBrowserToolEnabled = settings.workspaceBrowserToolEnabled ?? false
        workspaceFileLinkToolEnabled = settings.workspaceFileLinkToolEnabled ?? false
        searchConversationToolEnabled = settings.searchConversationToolEnabled ?? false
        conversationContextToolEnabled = settings.conversationContextToolEnabled ?? true
        renameConversationTitleToolEnabled = settings.renameConversationTitleToolEnabled ?? true
        webRequestToolEnabled = settings.webRequestToolEnabled ?? false
        appleRemindersToolEnabled = settings.appleRemindersToolEnabled ?? false
        appleCalendarToolEnabled = settings.appleCalendarToolEnabled ?? false
        appleWalletToolEnabled = settings.appleWalletToolEnabled ?? false
        divingFishMaimaiToolEnabled = settings.divingFishMaimaiToolEnabled ?? false
        listDirectoryToolEnabled = settings.listDirectoryToolEnabled ?? false
        findFilesToolEnabled = settings.findFilesToolEnabled ?? false
        findTextInFilesToolEnabled = settings.findTextInFilesToolEnabled ?? false
        readFileToolEnabled = settings.readFileToolEnabled ?? false
        createFolderToolEnabled = settings.createFolderToolEnabled ?? false
        createFileToolEnabled = settings.createFileToolEnabled ?? false
        editFileToolEnabled = settings.editFileToolEnabled ?? false
        replaceStringToolEnabled = settings.replaceStringToolEnabled ?? false
        applyPatchToolEnabled = settings.applyPatchToolEnabled ?? false
        conversationSearchDefaultLimit = settings.conversationSearchDefaultLimit ?? 8
        projectContextDefaultFileLimit = settings.projectContextDefaultFileLimit ?? 4
        projectContextDefaultConversationLimit = settings.projectContextDefaultConversationLimit ?? 2
        projectFileReadDefaultLineLimit = settings.projectFileReadDefaultLineLimit ?? 200
        projectFileReadMaxCharacterLimit = settings.projectFileReadMaxCharacterLimit ?? 12_000
        projectFileSearchDefaultResultLimit = settings.projectFileSearchDefaultResultLimit ?? 20
        projectFileDirectoryDefaultResultLimit = settings.projectFileDirectoryDefaultResultLimit ?? 40
        projectContextIncludeSummaryByDefault = settings.projectContextIncludeSummaryByDefault ?? true
        automaticContextEnabled = settings.automaticContextEnabled ?? true
        automaticContextMaxCharacters = settings.automaticContextMaxCharacters ?? 2400
        automaticContextMemoryEntryLimit = settings.automaticContextMemoryEntryLimit ?? 4
        automaticContextMemoryEntryCharacterLimit = settings.automaticContextMemoryEntryCharacterLimit ?? 180
        automaticContextProjectSummaryCharacterLimit = settings.automaticContextProjectSummaryCharacterLimit ?? 220
        automaticTranscriptCompactionEnabled = settings.automaticTranscriptCompactionEnabled ?? true
        automaticTranscriptRecentTurnLimit = settings.automaticTranscriptRecentTurnLimit ?? 10
        automaticTranscriptTurnCharacterLimit = settings.automaticTranscriptTurnCharacterLimit ?? 500
        conversationContextDefaultTurnCount = settings.conversationContextDefaultTurnCount ?? 6
        webRequestTimeoutSeconds = settings.webRequestTimeoutSeconds ?? 20
        webRequestMaxResponseCharacters = settings.webRequestMaxResponseCharacters ?? 8000
        deviceStatusIncludeGeneralSection = settings.deviceStatusIncludeGeneralSection ?? true
        deviceStatusIncludePowerSection = settings.deviceStatusIncludePowerSection ?? true
        deviceStatusIncludeDisplaySection = settings.deviceStatusIncludeDisplaySection ?? true
        deviceStatusIncludeAudioSection = settings.deviceStatusIncludeAudioSection ?? false
        deviceStatusIncludeStorageSection = settings.deviceStatusIncludeStorageSection ?? true
        deviceStatusIncludeLocaleSection = settings.deviceStatusIncludeLocaleSection ?? true
        normalResponseModelIdentifier = settings.normalResponseModelIdentifier ?? ""
        normalResponseTemperature = settings.normalResponseTemperature ?? 0.3
        mergeTemperature = settings.mergeTemperature ?? 0.3
        chatTitleTemperature = settings.chatTitleTemperature ?? 0.2
        nodeTitleTemperature = settings.nodeTitleTemperature ?? 0.2
        chatNamingModeRawValue = settings.chatNamingModeRawValue ?? ""
        chatNamingModelIdentifier = settings.chatNamingModelIdentifier ?? ""
        periodicChatNamingEnabled = settings.periodicChatNamingEnabled ?? true
        periodicChatNamingInterval = settings.periodicChatNamingInterval ?? 8
        autoApprovePeriodicChatRename = settings.autoApprovePeriodicChatRename ?? true
        resetAutoRenameCountOnToolRename = settings.resetAutoRenameCountOnToolRename ?? true
        nodeNamingEnabled = settings.nodeNamingEnabled ?? true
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
        settings.activeSourceRawValue = activeSourceRawValue
        settings.workshopBaseURL = workshopBaseURL.isEmpty ? nil : workshopBaseURL
        settings.preferredAssistantName = preferredAssistantName.isEmpty ? nil : preferredAssistantName
        settings.preferredUserName = preferredUserName.isEmpty ? nil : preferredUserName
        settings.customSystemPrompt = customSystemPrompt.isEmpty ? nil : customSystemPrompt
        settings.selectedSystemPromptPackageIdentifier = selectedSystemPromptPackageIdentifier.isEmpty ? nil : selectedSystemPromptPackageIdentifier
        settings.customChatNamingPrompt = customChatNamingPrompt.isEmpty ? nil : customChatNamingPrompt
        settings.selectedChatNamingPromptPackageIdentifier = selectedChatNamingPromptPackageIdentifier.isEmpty ? nil : selectedChatNamingPromptPackageIdentifier
        settings.customNodeNamingPrompt = customNodeNamingPrompt.isEmpty ? nil : customNodeNamingPrompt
        settings.selectedNodeNamingPromptPackageIdentifier = selectedNodeNamingPromptPackageIdentifier.isEmpty ? nil : selectedNodeNamingPromptPackageIdentifier
        settings.skillsEnabled = mergedCompanionBool(incoming: skillsEnabled, current: settings.skillsEnabled)
        settings.toolsEnabled = mergedCompanionBool(incoming: toolsEnabled, current: settings.toolsEnabled)
        settings.currentDateTimeToolEnabled = mergedCompanionBool(incoming: currentDateTimeToolEnabled, current: settings.currentDateTimeToolEnabled)
        settings.currentLocationToolEnabled = mergedCompanionBool(incoming: currentLocationToolEnabled, current: settings.currentLocationToolEnabled)
        settings.deviceStatusToolEnabled = mergedCompanionBool(incoming: deviceStatusToolEnabled, current: settings.deviceStatusToolEnabled)
        settings.memoryToolEnabled = mergedCompanionBool(incoming: memoryToolEnabled, current: settings.memoryToolEnabled)
        settings.projectContextToolEnabled = mergedCompanionBool(incoming: projectContextToolEnabled, current: settings.projectContextToolEnabled)
        settings.workspaceBrowserToolEnabled = mergedCompanionBool(incoming: workspaceBrowserToolEnabled, current: settings.workspaceBrowserToolEnabled)
        settings.workspaceFileLinkToolEnabled = mergedCompanionBool(incoming: workspaceFileLinkToolEnabled, current: settings.workspaceFileLinkToolEnabled)
        settings.searchConversationToolEnabled = mergedCompanionBool(incoming: searchConversationToolEnabled, current: settings.searchConversationToolEnabled)
        settings.conversationContextToolEnabled = mergedCompanionBool(incoming: conversationContextToolEnabled, current: settings.conversationContextToolEnabled)
        settings.renameConversationTitleToolEnabled = mergedCompanionBool(incoming: renameConversationTitleToolEnabled, current: settings.renameConversationTitleToolEnabled)
        settings.webRequestToolEnabled = mergedCompanionBool(incoming: webRequestToolEnabled, current: settings.webRequestToolEnabled)
        settings.appleRemindersToolEnabled = mergedCompanionBool(incoming: appleRemindersToolEnabled, current: settings.appleRemindersToolEnabled)
        settings.appleCalendarToolEnabled = mergedCompanionBool(incoming: appleCalendarToolEnabled, current: settings.appleCalendarToolEnabled)
        settings.appleWalletToolEnabled = mergedCompanionBool(incoming: appleWalletToolEnabled, current: settings.appleWalletToolEnabled)
        settings.divingFishMaimaiToolEnabled = mergedCompanionBool(incoming: divingFishMaimaiToolEnabled, current: settings.divingFishMaimaiToolEnabled)
        settings.listDirectoryToolEnabled = mergedCompanionBool(incoming: listDirectoryToolEnabled, current: settings.listDirectoryToolEnabled)
        settings.findFilesToolEnabled = mergedCompanionBool(incoming: findFilesToolEnabled, current: settings.findFilesToolEnabled)
        settings.findTextInFilesToolEnabled = mergedCompanionBool(incoming: findTextInFilesToolEnabled, current: settings.findTextInFilesToolEnabled)
        settings.readFileToolEnabled = mergedCompanionBool(incoming: readFileToolEnabled, current: settings.readFileToolEnabled)
        settings.createFolderToolEnabled = mergedCompanionBool(incoming: createFolderToolEnabled, current: settings.createFolderToolEnabled)
        settings.createFileToolEnabled = mergedCompanionBool(incoming: createFileToolEnabled, current: settings.createFileToolEnabled)
        settings.editFileToolEnabled = mergedCompanionBool(incoming: editFileToolEnabled, current: settings.editFileToolEnabled)
        settings.replaceStringToolEnabled = mergedCompanionBool(incoming: replaceStringToolEnabled, current: settings.replaceStringToolEnabled)
        settings.applyPatchToolEnabled = mergedCompanionBool(incoming: applyPatchToolEnabled, current: settings.applyPatchToolEnabled)
        settings.conversationSearchDefaultLimit = mergedCompanionInt(incoming: conversationSearchDefaultLimit, current: settings.conversationSearchDefaultLimit)
        settings.projectContextDefaultFileLimit = mergedCompanionInt(incoming: projectContextDefaultFileLimit, current: settings.projectContextDefaultFileLimit)
        settings.projectContextDefaultConversationLimit = mergedCompanionInt(incoming: projectContextDefaultConversationLimit, current: settings.projectContextDefaultConversationLimit)
        settings.projectFileReadDefaultLineLimit = mergedCompanionInt(incoming: projectFileReadDefaultLineLimit, current: settings.projectFileReadDefaultLineLimit)
        settings.projectFileReadMaxCharacterLimit = mergedCompanionInt(incoming: projectFileReadMaxCharacterLimit, current: settings.projectFileReadMaxCharacterLimit)
        settings.projectFileSearchDefaultResultLimit = mergedCompanionInt(incoming: projectFileSearchDefaultResultLimit, current: settings.projectFileSearchDefaultResultLimit)
        settings.projectFileDirectoryDefaultResultLimit = mergedCompanionInt(incoming: projectFileDirectoryDefaultResultLimit, current: settings.projectFileDirectoryDefaultResultLimit)
        settings.projectContextIncludeSummaryByDefault = mergedCompanionBool(incoming: projectContextIncludeSummaryByDefault, current: settings.projectContextIncludeSummaryByDefault)
        settings.automaticContextEnabled = automaticContextEnabled
        settings.automaticContextMaxCharacters = automaticContextMaxCharacters
        settings.automaticContextMemoryEntryLimit = automaticContextMemoryEntryLimit
        settings.automaticContextMemoryEntryCharacterLimit = automaticContextMemoryEntryCharacterLimit
        settings.automaticContextProjectSummaryCharacterLimit = automaticContextProjectSummaryCharacterLimit
        settings.automaticTranscriptCompactionEnabled = automaticTranscriptCompactionEnabled
        settings.automaticTranscriptRecentTurnLimit = automaticTranscriptRecentTurnLimit
        settings.automaticTranscriptTurnCharacterLimit = automaticTranscriptTurnCharacterLimit
        settings.conversationContextDefaultTurnCount = conversationContextDefaultTurnCount
        settings.webRequestTimeoutSeconds = webRequestTimeoutSeconds
        settings.webRequestMaxResponseCharacters = webRequestMaxResponseCharacters
        settings.deviceStatusIncludeGeneralSection = deviceStatusIncludeGeneralSection
        settings.deviceStatusIncludePowerSection = deviceStatusIncludePowerSection
        settings.deviceStatusIncludeDisplaySection = deviceStatusIncludeDisplaySection
        settings.deviceStatusIncludeAudioSection = deviceStatusIncludeAudioSection
        settings.deviceStatusIncludeStorageSection = deviceStatusIncludeStorageSection
        settings.deviceStatusIncludeLocaleSection = deviceStatusIncludeLocaleSection
        settings.normalResponseModelIdentifier = normalResponseModelIdentifier.isEmpty ? nil : normalResponseModelIdentifier
        settings.normalResponseTemperature = normalResponseTemperature
        settings.mergeTemperature = mergeTemperature
        settings.chatTitleTemperature = chatTitleTemperature
        settings.nodeTitleTemperature = nodeTitleTemperature
        settings.chatNamingModeRawValue = chatNamingModeRawValue.isEmpty ? nil : chatNamingModeRawValue
        settings.chatNamingModelIdentifier = chatNamingModelIdentifier.isEmpty ? nil : chatNamingModelIdentifier
        settings.periodicChatNamingEnabled = periodicChatNamingEnabled
        settings.periodicChatNamingInterval = periodicChatNamingInterval
        settings.autoApprovePeriodicChatRename = autoApprovePeriodicChatRename
        settings.resetAutoRenameCountOnToolRename = resetAutoRenameCountOnToolRename
        settings.nodeNamingEnabled = nodeNamingEnabled
        settings.nodeNamingModelIdentifier = nodeNamingModelIdentifier.isEmpty ? nil : nodeNamingModelIdentifier
        settings.mergeModelIdentifier = mergeModelIdentifier.isEmpty ? nil : mergeModelIdentifier
        settings.foundationModelIdentifier = mergedCompanionValue(incoming: foundationModelIdentifier, current: settings.foundationModelIdentifier)
        settings.appleManagedLocalModelIdentifier = mergedCompanionValue(incoming: appleManagedLocalModelIdentifier, current: settings.appleManagedLocalModelIdentifier)
        settings.externalLocalEndpoint = mergedCompanionValue(incoming: externalLocalEndpoint, current: settings.externalLocalEndpoint)
        settings.externalLocalModelIdentifier = mergedCompanionValue(incoming: externalLocalModelIdentifier, current: settings.externalLocalModelIdentifier)
        settings.openAIBaseURL = mergedCompanionValue(incoming: openAIBaseURL, current: settings.openAIBaseURL)
        settings.openAIAPIKey = mergedCompanionValue(incoming: openAIAPIKey, current: settings.openAIAPIKey)
        settings.openAIModelIdentifier = mergedCompanionValue(incoming: openAIModelIdentifier, current: settings.openAIModelIdentifier)
        settings.updatedAt = updatedAt
    }

    func hasMeaningfulDifferences(comparedTo settings: ModelServiceSettings) -> Bool {
        if activeSourceRawValue != settings.activeSourceRawValue { return true }
        if workshopBaseURL != (settings.workshopBaseURL ?? "") { return true }
        if preferredAssistantName != (settings.preferredAssistantName ?? "") { return true }
        if preferredUserName != (settings.preferredUserName ?? "") { return true }
        if customSystemPrompt != (settings.customSystemPrompt ?? "") { return true }
        if selectedSystemPromptPackageIdentifier != (settings.selectedSystemPromptPackageIdentifier ?? "") { return true }
        if customChatNamingPrompt != (settings.customChatNamingPrompt ?? "") { return true }
        if selectedChatNamingPromptPackageIdentifier != (settings.selectedChatNamingPromptPackageIdentifier ?? "") { return true }
        if customNodeNamingPrompt != (settings.customNodeNamingPrompt ?? "") { return true }
        if selectedNodeNamingPromptPackageIdentifier != (settings.selectedNodeNamingPromptPackageIdentifier ?? "") { return true }
        if differs(skillsEnabled, from: settings.skillsEnabled) { return true }
        if differs(toolsEnabled, from: settings.toolsEnabled) { return true }
        if differs(currentDateTimeToolEnabled, from: settings.currentDateTimeToolEnabled) { return true }
        if differs(currentLocationToolEnabled, from: settings.currentLocationToolEnabled) { return true }
        if differs(deviceStatusToolEnabled, from: settings.deviceStatusToolEnabled) { return true }
        if differs(memoryToolEnabled, from: settings.memoryToolEnabled) { return true }
        if differs(projectContextToolEnabled, from: settings.projectContextToolEnabled) { return true }
        if differs(workspaceBrowserToolEnabled, from: settings.workspaceBrowserToolEnabled) { return true }
        if differs(workspaceFileLinkToolEnabled, from: settings.workspaceFileLinkToolEnabled) { return true }
        if differs(searchConversationToolEnabled, from: settings.searchConversationToolEnabled) { return true }
        if differs(conversationContextToolEnabled, from: settings.conversationContextToolEnabled) { return true }
        if differs(renameConversationTitleToolEnabled, from: settings.renameConversationTitleToolEnabled) { return true }
        if differs(webRequestToolEnabled, from: settings.webRequestToolEnabled) { return true }
        if differs(appleRemindersToolEnabled, from: settings.appleRemindersToolEnabled) { return true }
        if differs(appleCalendarToolEnabled, from: settings.appleCalendarToolEnabled) { return true }
        if differs(appleWalletToolEnabled, from: settings.appleWalletToolEnabled) { return true }
        if differs(divingFishMaimaiToolEnabled, from: settings.divingFishMaimaiToolEnabled) { return true }
        if differs(listDirectoryToolEnabled, from: settings.listDirectoryToolEnabled) { return true }
        if differs(findFilesToolEnabled, from: settings.findFilesToolEnabled) { return true }
        if differs(findTextInFilesToolEnabled, from: settings.findTextInFilesToolEnabled) { return true }
        if differs(readFileToolEnabled, from: settings.readFileToolEnabled) { return true }
        if differs(createFolderToolEnabled, from: settings.createFolderToolEnabled) { return true }
        if differs(createFileToolEnabled, from: settings.createFileToolEnabled) { return true }
        if differs(editFileToolEnabled, from: settings.editFileToolEnabled) { return true }
        if differs(replaceStringToolEnabled, from: settings.replaceStringToolEnabled) { return true }
        if differs(applyPatchToolEnabled, from: settings.applyPatchToolEnabled) { return true }
        if differs(conversationSearchDefaultLimit, from: settings.conversationSearchDefaultLimit) { return true }
        if differs(projectContextDefaultFileLimit, from: settings.projectContextDefaultFileLimit) { return true }
        if differs(projectContextDefaultConversationLimit, from: settings.projectContextDefaultConversationLimit) { return true }
        if differs(projectFileReadDefaultLineLimit, from: settings.projectFileReadDefaultLineLimit) { return true }
        if differs(projectFileReadMaxCharacterLimit, from: settings.projectFileReadMaxCharacterLimit) { return true }
        if differs(projectFileSearchDefaultResultLimit, from: settings.projectFileSearchDefaultResultLimit) { return true }
        if differs(projectFileDirectoryDefaultResultLimit, from: settings.projectFileDirectoryDefaultResultLimit) { return true }
        if differs(projectContextIncludeSummaryByDefault, from: settings.projectContextIncludeSummaryByDefault) { return true }
        if automaticContextEnabled != (settings.automaticContextEnabled ?? true) { return true }
        if automaticContextMaxCharacters != (settings.automaticContextMaxCharacters ?? 2400) { return true }
        if automaticContextMemoryEntryLimit != (settings.automaticContextMemoryEntryLimit ?? 4) { return true }
        if automaticContextMemoryEntryCharacterLimit != (settings.automaticContextMemoryEntryCharacterLimit ?? 180) { return true }
        if automaticContextProjectSummaryCharacterLimit != (settings.automaticContextProjectSummaryCharacterLimit ?? 220) { return true }
        if automaticTranscriptCompactionEnabled != (settings.automaticTranscriptCompactionEnabled ?? true) { return true }
        if automaticTranscriptRecentTurnLimit != (settings.automaticTranscriptRecentTurnLimit ?? 10) { return true }
        if automaticTranscriptTurnCharacterLimit != (settings.automaticTranscriptTurnCharacterLimit ?? 500) { return true }
        if conversationContextDefaultTurnCount != (settings.conversationContextDefaultTurnCount ?? 6) { return true }
        if webRequestTimeoutSeconds != (settings.webRequestTimeoutSeconds ?? 20) { return true }
        if webRequestMaxResponseCharacters != (settings.webRequestMaxResponseCharacters ?? 8000) { return true }
        if deviceStatusIncludeGeneralSection != (settings.deviceStatusIncludeGeneralSection ?? true) { return true }
        if deviceStatusIncludePowerSection != (settings.deviceStatusIncludePowerSection ?? true) { return true }
        if deviceStatusIncludeDisplaySection != (settings.deviceStatusIncludeDisplaySection ?? true) { return true }
        if deviceStatusIncludeAudioSection != (settings.deviceStatusIncludeAudioSection ?? false) { return true }
        if deviceStatusIncludeStorageSection != (settings.deviceStatusIncludeStorageSection ?? true) { return true }
        if deviceStatusIncludeLocaleSection != (settings.deviceStatusIncludeLocaleSection ?? true) { return true }
        if normalResponseModelIdentifier != (settings.normalResponseModelIdentifier ?? "") { return true }
        if normalResponseTemperature != (settings.normalResponseTemperature ?? 0.3) { return true }
        if mergeTemperature != (settings.mergeTemperature ?? 0.3) { return true }
        if chatTitleTemperature != (settings.chatTitleTemperature ?? 0.2) { return true }
        if nodeTitleTemperature != (settings.nodeTitleTemperature ?? 0.2) { return true }
        if chatNamingModeRawValue != (settings.chatNamingModeRawValue ?? "") { return true }
        if chatNamingModelIdentifier != (settings.chatNamingModelIdentifier ?? "") { return true }
        if periodicChatNamingEnabled != (settings.periodicChatNamingEnabled ?? true) { return true }
        if periodicChatNamingInterval != (settings.periodicChatNamingInterval ?? 8) { return true }
        if autoApprovePeriodicChatRename != (settings.autoApprovePeriodicChatRename ?? true) { return true }
        if resetAutoRenameCountOnToolRename != (settings.resetAutoRenameCountOnToolRename ?? true) { return true }
        if nodeNamingEnabled != (settings.nodeNamingEnabled ?? true) { return true }
        if nodeNamingModelIdentifier != (settings.nodeNamingModelIdentifier ?? "") { return true }
        if mergeModelIdentifier != (settings.mergeModelIdentifier ?? "") { return true }
        if foundationModelIdentifier != settings.foundationModelIdentifier { return true }
        if appleManagedLocalModelIdentifier != settings.appleManagedLocalModelIdentifier { return true }
        if externalLocalEndpoint != settings.externalLocalEndpoint { return true }
        if externalLocalModelIdentifier != settings.externalLocalModelIdentifier { return true }
        if openAIBaseURL != settings.openAIBaseURL { return true }
        if openAIAPIKey != settings.openAIAPIKey { return true }
        if openAIModelIdentifier != settings.openAIModelIdentifier { return true }
        return false
    }

    var semanticSignature: String {
        var components: [String] = []
        components.append(activeSourceRawValue)
        components.append(workshopBaseURL)
        components.append(preferredAssistantName)
        components.append(preferredUserName)
        components.append(customSystemPrompt)
        components.append(selectedSystemPromptPackageIdentifier)
        components.append(customChatNamingPrompt)
        components.append(selectedChatNamingPromptPackageIdentifier)
        components.append(customNodeNamingPrompt)
        components.append(selectedNodeNamingPromptPackageIdentifier)
        append(skillsEnabled, to: &components)
        append(toolsEnabled, to: &components)
        append(currentDateTimeToolEnabled, to: &components)
        append(currentLocationToolEnabled, to: &components)
        append(deviceStatusToolEnabled, to: &components)
        append(memoryToolEnabled, to: &components)
        append(projectContextToolEnabled, to: &components)
        append(workspaceBrowserToolEnabled, to: &components)
        append(workspaceFileLinkToolEnabled, to: &components)
        append(searchConversationToolEnabled, to: &components)
        append(conversationContextToolEnabled, to: &components)
        append(renameConversationTitleToolEnabled, to: &components)
        append(webRequestToolEnabled, to: &components)
        append(appleRemindersToolEnabled, to: &components)
        append(appleCalendarToolEnabled, to: &components)
        append(appleWalletToolEnabled, to: &components)
        append(divingFishMaimaiToolEnabled, to: &components)
        append(listDirectoryToolEnabled, to: &components)
        append(findFilesToolEnabled, to: &components)
        append(findTextInFilesToolEnabled, to: &components)
        append(readFileToolEnabled, to: &components)
        append(createFolderToolEnabled, to: &components)
        append(createFileToolEnabled, to: &components)
        append(editFileToolEnabled, to: &components)
        append(replaceStringToolEnabled, to: &components)
        append(applyPatchToolEnabled, to: &components)
        append(conversationSearchDefaultLimit, to: &components)
        append(projectContextDefaultFileLimit, to: &components)
        append(projectContextDefaultConversationLimit, to: &components)
        append(projectFileReadDefaultLineLimit, to: &components)
        append(projectFileReadMaxCharacterLimit, to: &components)
        append(projectFileSearchDefaultResultLimit, to: &components)
        append(projectFileDirectoryDefaultResultLimit, to: &components)
        append(projectContextIncludeSummaryByDefault, to: &components)
        components.append(String(automaticContextEnabled))
        components.append(String(automaticContextMaxCharacters))
        components.append(String(automaticContextMemoryEntryLimit))
        components.append(String(automaticContextMemoryEntryCharacterLimit))
        components.append(String(automaticContextProjectSummaryCharacterLimit))
        components.append(String(automaticTranscriptCompactionEnabled))
        components.append(String(automaticTranscriptRecentTurnLimit))
        components.append(String(automaticTranscriptTurnCharacterLimit))
        components.append(String(conversationContextDefaultTurnCount))
        components.append(String(webRequestTimeoutSeconds))
        components.append(String(webRequestMaxResponseCharacters))
        components.append(String(deviceStatusIncludeGeneralSection))
        components.append(String(deviceStatusIncludePowerSection))
        components.append(String(deviceStatusIncludeDisplaySection))
        components.append(String(deviceStatusIncludeAudioSection))
        components.append(String(deviceStatusIncludeStorageSection))
        components.append(String(deviceStatusIncludeLocaleSection))
        components.append(normalResponseModelIdentifier)
        components.append(String(normalResponseTemperature))
        components.append(String(mergeTemperature))
        components.append(String(chatTitleTemperature))
        components.append(String(nodeTitleTemperature))
        components.append(chatNamingModeRawValue)
        components.append(chatNamingModelIdentifier)
        components.append(String(periodicChatNamingEnabled))
        components.append(String(periodicChatNamingInterval))
        components.append(String(autoApprovePeriodicChatRename))
        components.append(String(resetAutoRenameCountOnToolRename))
        components.append(String(nodeNamingEnabled))
        components.append(nodeNamingModelIdentifier)
        components.append(mergeModelIdentifier)
        components.append(foundationModelIdentifier)
        components.append(appleManagedLocalModelIdentifier)
        components.append(externalLocalEndpoint)
        components.append(externalLocalModelIdentifier)
        components.append(openAIBaseURL)
        components.append(openAIAPIKey)
        components.append(openAIModelIdentifier)
        return components.joined(separator: "\u{1F}")
    }

    private func mergedCompanionValue(incoming: String, current: String) -> String {
        let trimmedIncoming = incoming.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCurrent = current.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedIncoming.isEmpty, trimmedCurrent.isEmpty == false else {
            return incoming
        }
        return current
    }

    private func mergedCompanionBool(incoming: Bool?, current: Bool?) -> Bool? {
        incoming ?? current
    }

    private func mergedCompanionInt(incoming: Int?, current: Int?) -> Int? {
        incoming ?? current
    }

    private func differs<T: Equatable>(_ incoming: T?, from current: T?) -> Bool {
        guard let incoming else {
            return false
        }
        return incoming != current
    }

    private func append<T>(_ value: T?, to components: inout [String]) {
        if let value {
            components.append(String(describing: value))
        } else {
            components.append("<nil>")
        }
    }
}

@MainActor
final class WatchCompanionSyncService: NSObject {
    static let shared = WatchCompanionSyncService()

    private enum Keys {
        static let type = "type"
        static let settings = "settings"
        static let chatPayload = "chatPayload"
        static let watchChatPayload = "watchChatPayload"
    }

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    private var modelContainer: ModelContainer?
    private var hasActivatedSession = false
    private var settingsWatchTask: Task<Void, Never>?
    private var lastPushedSettingsUpdatedAt: Date?
    private var lastPushedSettingsSignature: String?

    func start(modelContainer: ModelContainer) {
        self.modelContainer = modelContainer
        guard WCSession.isSupported() else {
            return
        }
        let session = WCSession.default
        session.delegate = self
        if hasActivatedSession == false {
            session.activate()
            hasActivatedSession = true
        }
        startSettingsWatcher()
        pushSettingsIfNeeded()
    }

    func pushSettingsIfNeeded(force: Bool = false) {
        guard let modelContainer, WCSession.isSupported() else {
            return
        }
        let session = WCSession.default
        guard session.activationState == .activated else {
            return
        }
        do {
            let context = ModelContext(modelContainer)
            let settings = try ModelServiceSettingsRepository(modelContext: context).loadOrCreateSettings()
            let snapshot = WatchCompanionSettingsSnapshot(settings: settings)
            let signature = snapshot.semanticSignature
            if force == false, lastPushedSettingsSignature == signature {
                return
            }
            let data = try encoder.encode(snapshot)
            try session.updateApplicationContext([
                Keys.type: Keys.settings,
                Keys.settings: data
            ])
            lastPushedSettingsUpdatedAt = settings.updatedAt
            lastPushedSettingsSignature = signature
        } catch {
        }
    }

    private func startSettingsWatcher() {
        settingsWatchTask?.cancel()
        settingsWatchTask = Task { [weak self] in
            while Task.isCancelled == false {
                try? await Task.sleep(for: .seconds(2))
                await MainActor.run {
                    self?.pushSettingsIfNeeded()
                }
            }
        }
    }

    private func applySettingsSnapshot(_ snapshot: WatchCompanionSettingsSnapshot) {
        guard let modelContainer else {
            return
        }
        do {
            let context = ModelContext(modelContainer)
            let settings = try ModelServiceSettingsRepository(modelContext: context).loadOrCreateSettings()
            guard snapshot.updatedAt > settings.updatedAt else {
                return
            }
            guard snapshot.hasMeaningfulDifferences(comparedTo: settings) else {
                lastPushedSettingsSignature = snapshot.semanticSignature
                return
            }
            snapshot.apply(to: settings)
            try context.save()
            lastPushedSettingsUpdatedAt = snapshot.updatedAt
            lastPushedSettingsSignature = snapshot.semanticSignature
        } catch {
        }
    }

    private func importWatchChatPayload(_ data: Data) {
        guard let modelContainer else {
            return
        }
        do {
            let context = ModelContext(modelContainer)
            let archiveService = ChatArchiveService(modelContext: context)
            _ = try archiveService.upsertSyncedChatPayloadData(data)
        } catch {
        }
    }
}

extension WatchCompanionSyncService: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor in
            self.lastPushedSettingsUpdatedAt = nil
            self.lastPushedSettingsSignature = nil
            self.pushSettingsIfNeeded(force: true)
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        Task { @MainActor in
            self.lastPushedSettingsUpdatedAt = nil
            self.lastPushedSettingsSignature = nil
        }
        session.activate()
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in
            guard let type = applicationContext[Keys.type] as? String, type == Keys.settings else {
                return
            }
            guard let data = applicationContext[Keys.settings] as? Data else {
                return
            }
            guard let snapshot = try? self.decoder.decode(WatchCompanionSettingsSnapshot.self, from: data) else {
                return
            }
            self.applySettingsSnapshot(snapshot)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            guard session.activationState == .activated else {
                return
            }
            self.pushSettingsIfNeeded(force: true)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor in
            guard let type = userInfo[Keys.type] as? String, type == Keys.watchChatPayload,
                  let data = userInfo[Keys.chatPayload] as? Data else {
                return
            }
            self.importWatchChatPayload(data)
        }
    }
}
#endif
