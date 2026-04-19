import Foundation
import SwiftData
import Darwin

extension LocalConversationEngine {
    func resolvedToolConfiguration(conversationID: UUID? = nil) -> AgentToolConfiguration {
        let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        var enabledToolNames = Set<AgentToolName>()

        for toolName in AgentToolName.allCases {
            switch toolName {
            case .currentDateTime:
                if settings?.currentDateTimeToolEnabled ?? true {
                    enabledToolNames.insert(toolName)
                }
            case .currentLocation:
                if settings?.currentLocationToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .deviceStatus:
                if settings?.deviceStatusToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .memory:
                if settings?.memoryToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .projectContext:
                if settings?.projectContextToolEnabled ?? true {
                    enabledToolNames.insert(toolName)
                }
            case .workspaceBrowser:
                if settings?.workspaceBrowserToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .workspaceFileLink:
                if settings?.workspaceFileLinkToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .renderMarkdownPDF:
                if settings?.renderMarkdownPDFToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .searchConversation:
                if settings?.searchConversationToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .conversationContext:
                if settings?.conversationContextToolEnabled ?? true {
                    enabledToolNames.insert(toolName)
                }
            case .renameConversationTitle:
                if settings?.renameConversationTitleToolEnabled ?? true {
                    enabledToolNames.insert(toolName)
                }
            case .webRequest:
                if settings?.webRequestToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .localShellRuntime:
                if settings?.localShellRuntimeToolEnabled ?? settings?.execBashCommandToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .appleReminders:
                if settings?.appleRemindersToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .appleCalendar:
                if settings?.appleCalendarToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .appleWallet:
                if settings?.appleWalletToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .divingFishMaimai:
                if settings?.divingFishMaimaiToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .listDirectory:
                if settings?.listDirectoryToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .findFiles:
                if settings?.findFilesToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .findTextInFiles:
                if settings?.findTextInFilesToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .readFile:
                if settings?.readFileToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .createFolder:
                if settings?.createFolderToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .createFile:
                if settings?.createFileToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .editFile:
                if settings?.editFileToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .replaceString:
                if settings?.replaceStringToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            case .applyPatch:
                if settings?.applyPatchToolEnabled ?? false {
                    enabledToolNames.insert(toolName)
                }
            }
        }

        let remindersAccessMode = AppleRemindersToolAccessMode(
            rawValue: settings?.appleRemindersAccessModeRawValue ?? ""
        ) ?? .readOnly
        let remindersAllowedGroupIdentifiers = Set(
            (settings?.appleRemindersAllowedGroupIdentifiersRawValue ?? "")
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.isEmpty == false }
        )
        let calendarAccessMode = AppleCalendarToolAccessMode(
            rawValue: settings?.appleCalendarAccessModeRawValue ?? ""
        ) ?? .readOnly
        let calendarAllowedGroupIdentifiers = Set(
            (settings?.appleCalendarAllowedGroupIdentifiersRawValue ?? "")
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.isEmpty == false }
        )
        let walletAccessMode = AppleWalletToolAccessMode(
            rawValue: settings?.appleWalletAccessModeRawValue ?? ""
        ) ?? .readOnly
        let walletAllowedTemplateIdentifiers = Set(
            (settings?.appleWalletAllowedTemplateIdentifiersRawValue ?? "")
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.isEmpty == false }
        )
        let shellStorageLocation = LocalShellRuntimeStorageLocation(
            rawValue: settings?.localShellRuntimeStorageLocationRawValue ?? ""
        ) ?? .local
        let shellWorkingDirectory = settings?.localShellRuntimeDefaultWorkingDirectory?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedWorkingDirectory = shellWorkingDirectory?.isEmpty == false
            ? shellWorkingDirectory!
            : resolvedShellUserHomeDirectoryPath()
        let divingFishMaimaiUsername = settings?.divingFishMaimaiUsername?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let conversation = conversationID.flatMap { try? fetchConversationForToolOptions(id: $0) }
        let toolAccessMode = conversation?.toolAccessMode ?? .inherit
        let toolCallLimit = conversation?.toolCallLimit.map { max(min($0, Self.softToolCallLimit), 0) } ?? Self.softToolCallLimit
        let resolvedToolsEnabled = settings?.toolsEnabled ?? true

        switch toolAccessMode {
        case .inherit:
            break
        case .disabled:
            enabledToolNames.removeAll()
        case .readOnly:
            enabledToolNames.subtract([
                .localShellRuntime,
                .appleReminders,
                .appleCalendar,
                .appleWallet,
                .divingFishMaimai,
                .renderMarkdownPDF,
                .createFolder,
                .createFile,
                .editFile,
                .replaceString,
                .applyPatch
            ])
        case .standard:
            break
        }

        return AgentToolConfiguration(
            toolsEnabled: resolvedToolsEnabled && toolAccessMode != .disabled && toolCallLimit > 0,
            enabledToolNames: enabledToolNames,
            toolCallLimit: toolCallLimit,
            conversationSearchDefaultLimit: max(settings?.conversationSearchDefaultLimit ?? 4, 1),
            projectContextDefaultFileLimit: max(settings?.projectContextDefaultFileLimit ?? 12, 1),
            projectContextDefaultConversationLimit: max(settings?.projectContextDefaultConversationLimit ?? 8, 1),
            projectContextIncludeSummaryByDefault: settings?.projectContextIncludeSummaryByDefault ?? true,
            automaticContextEnabled: settings?.automaticContextEnabled ?? true,
            automaticContextMaxCharacters: max(settings?.automaticContextMaxCharacters ?? 2400, 400),
            automaticContextMemoryEntryLimit: max(settings?.automaticContextMemoryEntryLimit ?? 4, 1),
            automaticContextMemoryEntryCharacterLimit: max(settings?.automaticContextMemoryEntryCharacterLimit ?? 180, 60),
            automaticContextProjectSummaryCharacterLimit: max(settings?.automaticContextProjectSummaryCharacterLimit ?? 220, 80),
            automaticTranscriptCompactionEnabled: settings?.automaticTranscriptCompactionEnabled ?? true,
            automaticTranscriptRecentTurnLimit: max(settings?.automaticTranscriptRecentTurnLimit ?? 10, 2),
            automaticTranscriptTurnCharacterLimit: max(settings?.automaticTranscriptTurnCharacterLimit ?? 500, 120),
            conversationContextDefaultTurnCount: max(settings?.conversationContextDefaultTurnCount ?? 6, 1),
            webRequestTimeoutSeconds: max(settings?.webRequestTimeoutSeconds ?? 20, 5),
            webRequestMaxResponseCharacters: max(settings?.webRequestMaxResponseCharacters ?? 4000, 200),
            localShellRuntimeTimeoutSeconds: max(settings?.localShellRuntimeTimeoutSeconds ?? 4, 1),
            localShellRuntimeMaxOutputCharacters: max(settings?.localShellRuntimeMaxOutputCharacters ?? 6000, 500),
            localShellRuntimeDefaultWorkingDirectory: resolvedWorkingDirectory,
            localShellRuntimeStorageLocation: shellStorageLocation,
            deviceStatusIncludeGeneralSection: settings?.deviceStatusIncludeGeneralSection ?? true,
            deviceStatusIncludePowerSection: settings?.deviceStatusIncludePowerSection ?? true,
            deviceStatusIncludeDisplaySection: settings?.deviceStatusIncludeDisplaySection ?? true,
            deviceStatusIncludeAudioSection: settings?.deviceStatusIncludeAudioSection ?? true,
            deviceStatusIncludeStorageSection: settings?.deviceStatusIncludeStorageSection ?? true,
            deviceStatusIncludeLocaleSection: settings?.deviceStatusIncludeLocaleSection ?? true,
            remindersAccessMode: remindersAccessMode,
            remindersAllowedGroupIdentifiers: remindersAllowedGroupIdentifiers,
            calendarAccessMode: calendarAccessMode,
            calendarAllowedGroupIdentifiers: calendarAllowedGroupIdentifiers,
            walletAccessMode: walletAccessMode,
            walletAllowedTemplateIdentifiers: walletAllowedTemplateIdentifiers,
            divingFishMaimaiUsername: divingFishMaimaiUsername,
            projectFileReadDefaultLineLimit: max(settings?.projectFileReadDefaultLineLimit ?? 200, 20),
            projectFileReadMaxCharacterLimit: max(settings?.projectFileReadMaxCharacterLimit ?? 12_000, 1000),
            projectFileSearchDefaultResultLimit: max(settings?.projectFileSearchDefaultResultLimit ?? 20, 1),
            projectFileDirectoryDefaultResultLimit: max(settings?.projectFileDirectoryDefaultResultLimit ?? 40, 1)
        )
    }

    private func fetchConversationForToolOptions(id: UUID) throws -> Conversation? {
        try modelContext.fetch(FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == id })).first
    }

    func resolvedSkillConfiguration() -> AgentSkillConfiguration {
        let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        guard settings?.skillsEnabled ?? true else {
            return AgentSkillConfiguration(skillsEnabled: false, availableSkills: [])
        }

        let descriptor = FetchDescriptor<WorkshopSkillPackage>()
        let packages = (try? modelContext.fetch(descriptor)) ?? []
        let enabledPackages = packages
            .filter(\.enabled)
            .sorted {
                let left = $0.nickname.isEmpty ? $0.name : $0.nickname
                let right = $1.nickname.isEmpty ? $1.name : $1.nickname
                return left.localizedCaseInsensitiveCompare(right) == .orderedAscending
            }

        return AgentSkillConfiguration(
            skillsEnabled: settings?.skillsEnabled ?? true,
            availableSkills: enabledPackages.map { package in
                AgentSkillSummary(
                    name: package.name,
                    displayName: package.nickname.isEmpty ? package.name : package.nickname,
                    summaryText: package.summaryText
                )
            }
        )
    }

    func resolvedNormalResponseTemperature() -> Double {
        let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        return max(settings?.normalResponseTemperature ?? 0.3, 0)
    }

    func resolvedShellUserHomeDirectoryPath() -> String {
        if let directoryPointer = getpwuid(getuid())?.pointee.pw_dir {
            let accountHome = String(cString: directoryPointer).trimmingCharacters(in: .whitespacesAndNewlines)
            if accountHome.isEmpty == false {
                return accountHome
            }
        }
        if let accountHome = NSHomeDirectoryForUser(NSUserName())?.trimmingCharacters(in: .whitespacesAndNewlines),
           accountHome.isEmpty == false {
            return accountHome
        }
        return NSHomeDirectory().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
