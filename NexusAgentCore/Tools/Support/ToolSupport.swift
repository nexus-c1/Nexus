import Foundation
import OSLog
import SwiftData
#if canImport(EventKit)
import EventKit
#endif
#if canImport(FoundationModels)
import FoundationModels
#endif

struct ToolTranscriptEntry: Sendable {
    let roleLabel: String
    let text: String
}

struct ProjectFileToolRequest: Sendable {
    let toolName: AgentToolName
    let path: String?
    let sourcePath: String?
    let outputPath: String?
    let content: String?
    let pattern: String?
    let oldString: String?
    let newString: String?
    let replaceAll: Bool?
    let offset: Int?
    let limit: Int?
    let patch: String?

    init(
        toolName: AgentToolName,
        path: String? = nil,
        sourcePath: String? = nil,
        outputPath: String? = nil,
        content: String? = nil,
        pattern: String? = nil,
        oldString: String? = nil,
        newString: String? = nil,
        replaceAll: Bool? = nil,
        offset: Int? = nil,
        limit: Int? = nil,
        patch: String? = nil
    ) {
        self.toolName = toolName
        self.path = path
        self.sourcePath = sourcePath
        self.outputPath = outputPath
        self.content = content
        self.pattern = pattern
        self.oldString = oldString
        self.newString = newString
        self.replaceAll = replaceAll
        self.offset = offset
        self.limit = limit
        self.patch = patch
    }
}

func isReadSkillToolIdentifier(_ rawValue: String) -> Bool {
    normalizedToolIdentifier(rawValue) == normalizedToolIdentifier(ReadSkillTool.toolName)
}

struct AgentToolConfiguration: Sendable {
    let toolsEnabled: Bool
    let enabledToolNames: Set<AgentToolName>
    let toolCallLimit: Int
    let conversationSearchDefaultLimit: Int
    let projectContextDefaultFileLimit: Int
    let projectContextDefaultConversationLimit: Int
    let projectContextIncludeSummaryByDefault: Bool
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
    let localShellRuntimeTimeoutSeconds: Int
    let localShellRuntimeMaxOutputCharacters: Int
    let localShellRuntimeDefaultWorkingDirectory: String
    let localShellRuntimeStorageLocation: LocalShellRuntimeStorageLocation
    let deviceStatusIncludeGeneralSection: Bool
    let deviceStatusIncludePowerSection: Bool
    let deviceStatusIncludeDisplaySection: Bool
    let deviceStatusIncludeAudioSection: Bool
    let deviceStatusIncludeStorageSection: Bool
    let deviceStatusIncludeLocaleSection: Bool
    let remindersAccessMode: AppleRemindersToolAccessMode
    let remindersAllowedGroupIdentifiers: Set<String>
    let calendarAccessMode: AppleCalendarToolAccessMode
    let calendarAllowedGroupIdentifiers: Set<String>
    let walletAccessMode: AppleWalletToolAccessMode
    let walletAllowedTemplateIdentifiers: Set<String>
    let divingFishMaimaiUsername: String
    let projectFileReadDefaultLineLimit: Int
    let projectFileReadMaxCharacterLimit: Int
    let projectFileSearchDefaultResultLimit: Int
    let projectFileDirectoryDefaultResultLimit: Int

    var hasEnabledTools: Bool {
        toolsEnabled && enabledToolNames.isEmpty == false
    }

    func isEnabled(_ toolName: AgentToolName) -> Bool {
        toolsEnabled && enabledToolNames.contains(toolName)
    }

    nonisolated func isReminderGroupAllowed(_ identifier: String) -> Bool {
        remindersAllowedGroupIdentifiers.isEmpty || remindersAllowedGroupIdentifiers.contains(identifier)
    }

    nonisolated func isCalendarGroupAllowed(_ identifier: String) -> Bool {
        calendarAllowedGroupIdentifiers.isEmpty || calendarAllowedGroupIdentifiers.contains(identifier)
    }

    nonisolated func isWalletTemplateAllowed(_ identifier: String) -> Bool {
        walletAllowedTemplateIdentifiers.isEmpty || walletAllowedTemplateIdentifiers.contains(identifier)
    }
}

struct AgentSkillSummary: Sendable {
    let name: String
    let displayName: String
    let summaryText: String
}

struct AgentSkillConfiguration: Sendable {
    let skillsEnabled: Bool
    let availableSkills: [AgentSkillSummary]

    var hasEnabledSkills: Bool {
        skillsEnabled && availableSkills.isEmpty == false
    }
}

struct AgentToolFailure: Sendable {
    let code: String
    let message: String
}

nonisolated func makeAgentToolFailure(
    toolName: AgentToolName,
    fallbackReason: String,
    error: Error? = nil
) -> AgentToolFailure {
    let detail = error.map(agentToolDetail(from:))
    let baseMessage: String

    switch toolName {
    case .currentDateTime:
        baseMessage = AppLocalization.string("I couldn't get the current date and time right now.", default: "I couldn't get the current date and time right now.")
    case .currentLocation:
        baseMessage = AppLocalization.string("I couldn't get the current location right now.", default: "I couldn't get the current location right now.")
    case .deviceStatus:
        baseMessage = AppLocalization.string("I couldn't read the current device status right now.", default: "I couldn't read the current device status right now.")
    case .memory:
        baseMessage = AppLocalization.string("I couldn't access memory right now.", default: "I couldn't access memory right now.")
    case .projectContext:
        baseMessage = AppLocalization.string("I couldn't load the current project context right now.", default: "I couldn't load the current project context right now.")
    case .workspaceBrowser:
        baseMessage = AppLocalization.string("I couldn't browse other projects or conversations right now.", default: "I couldn't browse other projects or conversations right now.")
    case .workspaceFileLink:
        baseMessage = AppLocalization.string("I couldn't prepare a file link right now.", default: "I couldn't prepare a file link right now.")
    case .renderMarkdownPDF:
        baseMessage = AppLocalization.string("I couldn't render the Markdown PDF right now.", default: "I couldn't render the Markdown PDF right now.")
    case .searchConversation:
        baseMessage = AppLocalization.string("I couldn't search the conversation right now.", default: "I couldn't search the conversation right now.")
    case .conversationContext:
        baseMessage = AppLocalization.string("I couldn't load recent conversation context right now.", default: "I couldn't load recent conversation context right now.")
    case .renameConversationTitle:
        baseMessage = AppLocalization.string("I couldn't rename the conversation right now.", default: "I couldn't rename the conversation right now.")
    case .webRequest:
        baseMessage = AppLocalization.string("I couldn't complete that web request right now.", default: "I couldn't complete that web request right now.")
    case .localShellRuntime:
        baseMessage = AppLocalization.string("I couldn't use the local shell runtime right now.", default: "I couldn't use the local shell runtime right now.")
    case .appleReminders:
        baseMessage = AppLocalization.string("I couldn't access Apple Reminders right now.", default: "I couldn't access Apple Reminders right now.")
    case .appleCalendar:
        baseMessage = AppLocalization.string("I couldn't access Apple Calendar right now.", default: "I couldn't access Apple Calendar right now.")
    case .appleWallet:
        baseMessage = AppLocalization.string("I couldn't manage Apple Wallet passes right now.", default: "I couldn't manage Apple Wallet passes right now.")
    case .divingFishMaimai:
        baseMessage = AppLocalization.string("I couldn't access Diving Fish maimai right now.", default: "I couldn't access Diving Fish maimai right now.")
    case .listDirectory, .findFiles, .findTextInFiles, .readFile, .createFolder, .createFile, .editFile, .replaceString, .applyPatch:
        baseMessage = AppLocalization.string("I couldn't access project files right now.", default: "I couldn't access project files right now.")
    }

    let message = detail.map { "\(baseMessage) \($0)" } ?? "\(baseMessage) \(fallbackReason)"
    return AgentToolFailure(code: "\(toolName.rawValue)_failed", message: message)
}

nonisolated private func agentToolDetail(from error: Error) -> String {
    if let urlError = error as? URLError {
        switch urlError.code {
        case .badURL:
            return AppLocalization.string("The URL was invalid.", default: "The URL was invalid.")
        case .timedOut:
            return AppLocalization.string("The request timed out.", default: "The request timed out.")
        case .notConnectedToInternet:
            return AppLocalization.string("The device appears to be offline.", default: "The device appears to be offline.")
        case .cannotFindHost, .cannotConnectToHost:
            return AppLocalization.string("The server could not be reached.", default: "The server could not be reached.")
        default:
            return AppLocalization.string("The system returned an error.", default: "The system returned an error.")
        }
    }

    let description = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
    if description.isEmpty {
        return AppLocalization.string("The system returned an error.", default: "The system returned an error.")
    }
    return description.hasSuffix(".") ? description : description + "."
}

actor ToolPersistenceBridge {
    typealias StartHandler = @Sendable (String, Data) async throws -> UUID
    typealias CompleteHandler = @Sendable (UUID, ToolCallStatus, Data?, String?, String?, String?) async throws -> Void
    typealias RecordHandler = @Sendable (String, Data, ToolCallStatus, Data?, String?, String?, String?) async throws -> UUID

    private let startHandler: StartHandler
    private let completeHandler: CompleteHandler
    private let recordHandler: RecordHandler
    private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "AgentTools")

    init(start: @escaping StartHandler, complete: @escaping CompleteHandler, record: @escaping RecordHandler) {
        self.startHandler = start
        self.completeHandler = complete
        self.recordHandler = record
    }

    func start(_ toolName: String, _ inputJSON: Data) async throws -> UUID {
        let callID = try await startHandler(toolName, inputJSON)
        logger.info("tool call started name=\(toolName, privacy: .public) id=\(callID.uuidString, privacy: .public)")
        return callID
    }

    func complete(
        _ toolCallID: UUID,
        _ status: ToolCallStatus,
        _ outputJSON: Data?,
        _ errorCode: String?,
        _ errorText: String?,
        _ resultSummary: String?
    ) async throws {
        logger.info(
            "tool call finished id=\(toolCallID.uuidString, privacy: .public) status=\(status.rawValue, privacy: .public) summary=\((resultSummary ?? errorText ?? "none"), privacy: .public)"
        )
        try await completeHandler(toolCallID, status, outputJSON, errorCode, errorText, resultSummary)
    }

    func record(
        _ toolName: String,
        _ inputJSON: Data,
        _ status: ToolCallStatus,
        _ outputJSON: Data?,
        _ errorCode: String?,
        _ errorText: String?,
        _ resultSummary: String?
    ) async throws -> UUID {
        let callID = try await recordHandler(toolName, inputJSON, status, outputJSON, errorCode, errorText, resultSummary)
        logger.info(
            "tool call recorded name=\(toolName, privacy: .public) id=\(callID.uuidString, privacy: .public) status=\(status.rawValue, privacy: .public) summary=\((resultSummary ?? errorText ?? "none"), privacy: .public)"
        )
        return callID
    }
}

actor AppToolBridge {
    private let transcriptEntries: [ToolTranscriptEntry]
    private let persistence: ToolPersistenceBridge
    private let memoryHandler: @Sendable (String, String, String?, String?, String?) async throws -> String
    private let projectContextHandler: @Sendable () async throws -> String
    private let workspaceBrowserHandler: @Sendable (String, String?, String?, String?, String?, String?, Bool?, Int?, Int?) async throws -> String
    private let workspaceFileLinkHandler: @Sendable (String?, String?) async throws -> String
    private let renderMarkdownPDFHandler: @Sendable (MarkdownPDFRenderRequest) async throws -> MarkdownPDFRenderResult
    private let renameConversationHandler: @Sendable (String) async throws -> String
    private let readSkillHandler: @Sendable (String) async throws -> String
    private let projectFileHandler: @Sendable (ProjectFileToolRequest) async throws -> String
    private let appendTurnAttachmentsHandler: @Sendable (UUID, [ConversationAttachment]) async throws -> Void
    private let authorizeShellCommandHandler: @Sendable (String, String, String?) async throws -> Void
    private let executeWalletToolHandler: @Sendable (AppleWalletToolRequest) async throws -> AppleWalletToolExecutionResult
    nonisolated let toolConfiguration: AgentToolConfiguration
    nonisolated let skillConfiguration: AgentSkillConfiguration
    nonisolated let shellCommandUserHomeDirectoryPath: String
    nonisolated let shellCommandContextDescription: String

    init(
        transcript: [ToolTranscriptEntry],
        persistence: ToolPersistenceBridge,
        toolConfiguration: AgentToolConfiguration,
        skillConfiguration: AgentSkillConfiguration,
        shellCommandUserHomeDirectoryPath: String,
        shellCommandContextDescription: String,
        executeWalletTool: @escaping @Sendable (AppleWalletToolRequest) async throws -> AppleWalletToolExecutionResult,
        authorizeShellCommand: @escaping @Sendable (String, String, String?) async throws -> Void,
        memory: @escaping @Sendable (String, String, String?, String?, String?) async throws -> String,
        projectContext: @escaping @Sendable () async throws -> String,
        workspaceBrowser: @escaping @Sendable (String, String?, String?, String?, String?, String?, Bool?, Int?, Int?) async throws -> String,
        workspaceFileLink: @escaping @Sendable (String?, String?) async throws -> String,
        renderMarkdownPDF: @escaping @Sendable (MarkdownPDFRenderRequest) async throws -> MarkdownPDFRenderResult,
        renameConversation: @escaping @Sendable (String) async throws -> String,
        projectFile: @escaping @Sendable (ProjectFileToolRequest) async throws -> String,
        appendTurnAttachments: @escaping @Sendable (UUID, [ConversationAttachment]) async throws -> Void,
        readSkill: @escaping @Sendable (String) async throws -> String
    ) {
        self.transcriptEntries = transcript
        self.persistence = persistence
        self.toolConfiguration = toolConfiguration
        self.skillConfiguration = skillConfiguration
        self.shellCommandUserHomeDirectoryPath = shellCommandUserHomeDirectoryPath
        self.shellCommandContextDescription = shellCommandContextDescription
        self.executeWalletToolHandler = executeWalletTool
        self.authorizeShellCommandHandler = authorizeShellCommand
        self.memoryHandler = memory
        self.projectContextHandler = projectContext
        self.workspaceBrowserHandler = workspaceBrowser
        self.workspaceFileLinkHandler = workspaceFileLink
        self.renderMarkdownPDFHandler = renderMarkdownPDF
        self.renameConversationHandler = renameConversation
        self.projectFileHandler = projectFile
        self.appendTurnAttachmentsHandler = appendTurnAttachments
        self.readSkillHandler = readSkill
    }

    func startToolCall(name: String, inputJSON: Data) async throws -> UUID {
        try await persistence.start(name, inputJSON)
    }

    func completeToolCall(
        id: UUID,
        status: ToolCallStatus,
        outputJSON: Data?,
        errorCode: String?,
        errorText: String?,
        resultSummary: String?
    ) async throws {
        try await persistence.complete(id, status, outputJSON, errorCode, errorText, resultSummary)
    }

    @discardableResult
    func recordToolCall(
        name: String,
        inputJSON: Data,
        status: ToolCallStatus,
        outputJSON: Data?,
        errorCode: String?,
        errorText: String?,
        resultSummary: String?
    ) async throws -> UUID {
        try await persistence.record(name, inputJSON, status, outputJSON, errorCode, errorText, resultSummary)
    }

    func transcript() -> [ToolTranscriptEntry] {
        transcriptEntries
    }

    func memory(
        action: String,
        scope: String,
        entryID: String?,
        title: String?,
        content: String?
    ) async throws -> String {
        try await memoryHandler(action, scope, entryID, title, content)
    }

    func projectContext() async throws -> String {
        try await projectContextHandler()
    }

    func workspaceBrowser(
        action: String,
        projectID: String?,
        conversationID: String?,
        scope: String?,
        query: String?,
        sortBy: String?,
        ascending: Bool?,
        limit: Int?,
        turnCount: Int?
    ) async throws -> String {
        try await workspaceBrowserHandler(action, projectID, conversationID, scope, query, sortBy, ascending, limit, turnCount)
    }

    func workspaceFileLink(path: String?, title: String?) async throws -> String {
        try await workspaceFileLinkHandler(path, title)
    }

    func renderMarkdownPDF(_ request: MarkdownPDFRenderRequest) async throws -> MarkdownPDFRenderResult {
        try await renderMarkdownPDFHandler(request)
    }

    func renameConversation(to proposedTitle: String) async throws -> String {
        try await renameConversationHandler(proposedTitle)
    }

    func projectFile(_ request: ProjectFileToolRequest) async throws -> String {
        try await projectFileHandler(request)
    }

    func appendTurnAttachments(turnID: UUID, attachments: [ConversationAttachment]) async throws {
        try await appendTurnAttachmentsHandler(turnID, attachments)
    }

    func readSkill(named skillName: String) async throws -> String {
        try await readSkillHandler(skillName)
    }

    func authorizeShellCommand(command: String, summary: String, suggestedPrefixRule: String?) async throws {
        try await authorizeShellCommandHandler(command, summary, suggestedPrefixRule)
    }

    func executeWalletTool(_ request: AppleWalletToolRequest) async throws -> AppleWalletToolExecutionResult {
        try await executeWalletToolHandler(request)
    }
}

#if canImport(FoundationModels)
struct FoundationModelsToolSuite {
    let bridge: AppToolBridge

    var tools: [any Tool] {
        guard bridge.toolConfiguration.hasEnabledTools || bridge.skillConfiguration.hasEnabledSkills else {
            return []
        }

        var availableTools: [any Tool] = []
        if bridge.skillConfiguration.hasEnabledSkills {
            availableTools.append(ReadSkillTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.currentDateTime) {
            availableTools.append(CurrentDateTimeTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.currentLocation),
           AgentToolName.currentLocation.isSupportedOnCurrentPlatform {
            availableTools.append(CurrentLocationTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.deviceStatus) {
            availableTools.append(DeviceStatusTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.memory) {
            availableTools.append(MemoryTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.projectContext) {
            availableTools.append(ProjectContextTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.workspaceBrowser) {
            availableTools.append(WorkspaceBrowserTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.workspaceFileLink) {
            availableTools.append(WorkspaceFileLinkTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.renderMarkdownPDF) {
            availableTools.append(RenderMarkdownPDFTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.listDirectory) {
            availableTools.append(ListDirectoryTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.findFiles) {
            availableTools.append(FindFilesTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.findTextInFiles) {
            availableTools.append(FindTextInFilesTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.readFile) {
            availableTools.append(ReadProjectFileTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.createFolder) {
            availableTools.append(CreateFolderTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.createFile) {
            availableTools.append(CreateProjectFileTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.editFile) {
            availableTools.append(EditProjectFileTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.replaceString) {
            availableTools.append(ReplaceStringTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.applyPatch) {
            availableTools.append(ApplyPatchTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.searchConversation) {
            availableTools.append(ConversationSearchTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.conversationContext) {
            availableTools.append(ConversationContextTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.renameConversationTitle) {
            availableTools.append(RenameConversationTitleTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.webRequest) {
            availableTools.append(WebRequestTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.localShellRuntime) {
            availableTools.append(LocalShellRuntimeTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.appleReminders),
           AgentToolName.appleReminders.isSupportedOnCurrentPlatform {
            availableTools.append(AppleRemindersTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.appleCalendar),
           AgentToolName.appleCalendar.isSupportedOnCurrentPlatform {
            availableTools.append(AppleCalendarTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.appleWallet),
           AgentToolName.appleWallet.isSupportedOnCurrentPlatform {
            availableTools.append(AppleWalletPassTool(bridge: bridge))
        }
        if bridge.toolConfiguration.isEnabled(.divingFishMaimai),
           AgentToolName.divingFishMaimai.isSupportedOnCurrentPlatform {
            availableTools.append(DivingFishMaimaiTool(bridge: bridge))
        }
        return availableTools
    }
}
#endif
