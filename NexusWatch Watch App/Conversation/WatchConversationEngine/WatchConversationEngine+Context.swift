import Foundation
import SwiftData

extension WatchConversationEngine {
    func contextBlocks(
        for settings: ModelServiceSettings,
        conversation: Conversation,
        project: Project?,
        transcript: [WatchProjectedTurn],
        transcriptLayoutBlocks: [ModelPromptContextBlock]
    ) -> [ModelPromptContextBlock] {
        guard settings.toolsEnabled ?? true else {
            return []
        }

        var blocks: [ModelPromptContextBlock] = []

        if settings.currentDateTimeToolEnabled ?? true {
            blocks.append(
                ModelPromptContextBlock(
                    title: "Current Date and Time",
                    content: Date.now.formatted(date: .complete, time: .shortened)
                )
            )
        }

        if settings.projectContextToolEnabled ?? true, let project {
            let projectText = """
            Title: \(project.title)
            Storage: \(project.storageDomain.displayName)
            Folder: \(project.workspaceFolderName)
            Root: \(project.workspaceRootPath)
            Conversation attached to this project: \(conversation.projectID != nil ? "yes" : "no")
            """
            blocks.append(ModelPromptContextBlock(title: "Project Context", content: projectText))
        }

        blocks.append(contentsOf: transcriptLayoutBlocks)

        if settings.conversationContextToolEnabled ?? true,
           let recentConversationBlock = AgentPromptContextSupport.recentConversationBlock(
                transcript: transcript,
                turnLimit: max(2, settings.conversationContextDefaultTurnCount ?? 6),
                roleDisplayName: { $0.role.rawValue.capitalized },
                displayText: { $0.displayText }
           ) {
            blocks.append(recentConversationBlock)
        }

        let enabledTools = availableTools(from: settings)
        if enabledTools.isEmpty == false {
            blocks.append(
                ModelPromptContextBlock(
                    title: "Enabled Capabilities",
                    content: enabledTools.map(\.displayName).joined(separator: ", ")
                )
            )
        }

        return blocks
    }

    func availableTools(from settings: ModelServiceSettings) -> [AgentToolName] {
        guard settings.toolsEnabled ?? true else {
            return []
        }

        return watchSupportedToolNames.filter { tool in
            switch tool {
            case .currentDateTime:
                settings.currentDateTimeToolEnabled ?? true
            case .currentLocation:
                settings.currentLocationToolEnabled ?? false
            case .deviceStatus:
                settings.deviceStatusToolEnabled ?? false
            case .memory:
                settings.memoryToolEnabled ?? false
            case .projectContext:
                settings.projectContextToolEnabled ?? true
            case .workspaceBrowser:
                settings.workspaceBrowserToolEnabled ?? false
            case .workspaceFileLink:
                settings.workspaceFileLinkToolEnabled ?? false
            case .renderMarkdownPDF:
                settings.renderMarkdownPDFToolEnabled ?? false
            case .searchConversation:
                settings.searchConversationToolEnabled ?? false
            case .conversationContext:
                settings.conversationContextToolEnabled ?? true
            case .renameConversationTitle:
                settings.renameConversationTitleToolEnabled ?? true
            case .webRequest:
                settings.webRequestToolEnabled ?? false
            case .localShellRuntime:
                settings.localShellRuntimeToolEnabled ?? settings.execBashCommandToolEnabled ?? false
            case .appleReminders:
                settings.appleRemindersToolEnabled ?? false
            case .appleCalendar:
                settings.appleCalendarToolEnabled ?? false
            case .appleWallet:
                settings.appleWalletToolEnabled ?? false
            case .divingFishMaimai:
                settings.divingFishMaimaiToolEnabled ?? false
            case .listDirectory, .findFiles, .findTextInFiles, .readFile, .createFolder, .createFile, .editFile, .replaceString, .applyPatch:
                false
            }
        }
    }

    var watchSupportedToolNames: [AgentToolName] {
        [
            .currentDateTime,
            .deviceStatus,
            .projectContext,
            .searchConversation,
            .conversationContext,
            .renameConversationTitle,
            .webRequest
        ]
    }

    func resolveProviderDescriptor(settings: ModelServiceSettings) throws -> WatchModelProviderDescriptor {
        switch settings.activeSource {
        case .foundationModels:
            return WatchModelProviderDescriptor(
                source: .foundationModels,
                providerLabel: ModelServiceSource.foundationModels.providerLabel,
                modelIdentifier: settings.foundationModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines),
                baseURL: nil,
                apiKey: nil
            )
        case .onDeviceModels:
            throw WatchConversationDataError.unsupportedSource(.onDeviceModels)
        case .localModelServer:
            let modelIdentifier = settings.externalLocalModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard modelIdentifier.isEmpty == false else {
                throw WatchConversationDataError.missingModelIdentifier
            }
            return WatchModelProviderDescriptor(
                source: .localModelServer,
                providerLabel: ModelServiceSource.localModelServer.providerLabel,
                modelIdentifier: modelIdentifier,
                baseURL: settings.externalLocalEndpoint.trimmingCharacters(in: .whitespacesAndNewlines),
                apiKey: nil
            )
        case .openAICompatibleHTTP:
            let apiKey = settings.openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let modelIdentifier = settings.openAIModelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard apiKey.isEmpty == false else {
                throw WatchConversationDataError.missingAPIKey
            }
            guard modelIdentifier.isEmpty == false else {
                throw WatchConversationDataError.missingModelIdentifier
            }
            return WatchModelProviderDescriptor(
                source: .openAICompatibleHTTP,
                providerLabel: ModelServiceSource.openAICompatibleHTTP.providerLabel,
                modelIdentifier: modelIdentifier,
                baseURL: settings.openAIBaseURL.trimmingCharacters(in: .whitespacesAndNewlines),
                apiKey: apiKey
            )
        }
    }

    func fetchConversation(id: UUID) throws -> Conversation {
        let descriptor = FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == id })
        guard let conversation = try modelContext.fetch(descriptor).first else {
            throw WatchConversationDataError.conversationNotFound(id)
        }
        return conversation
    }

    func fetchProject(id: UUID?) throws -> Project? {
        guard let id else {
            return nil
        }
        let descriptor = FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })
        return try modelContext.fetch(descriptor).first
    }
}
