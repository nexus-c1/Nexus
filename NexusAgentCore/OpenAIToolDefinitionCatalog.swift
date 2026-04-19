import Foundation

public struct OpenAIToolDefinitionCatalog {
    public struct Options: Sendable {
        public let enabledToolNames: Set<AgentToolName>
        public let includeSkills: Bool
        public let skillToolName: String?

        public init(
            enabledToolNames: Set<AgentToolName>,
            includeSkills: Bool = false,
            skillToolName: String? = nil
        ) {
            self.enabledToolNames = enabledToolNames
            self.includeSkills = includeSkills
            self.skillToolName = skillToolName
        }
    }

    public static func makeDefinitions(options: Options) -> [OpenAIAgentToolDefinition] {
        var definitions = [OpenAIAgentToolDefinition]()

        if options.includeSkills, let skillToolName = options.skillToolName {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: skillToolName,
                        description: "Read the full contents of an available skill by name.",
                        parameters: .object(
                            properties: [
                                "skillName": .string(description: "The skill name to load")
                            ],
                            required: ["skillName"]
                        )
                    )
                )
            )
        }

        if options.enabledToolNames.contains(.currentDateTime) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.currentDateTime.rawValue,
                        description: "Get the current local date and time.",
                        parameters: .object(properties: [:], required: [])
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.currentLocation), AgentToolName.currentLocation.isSupportedOnCurrentPlatform {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.currentLocation.rawValue,
                        description: "Get the user's current geographic location.",
                        parameters: .object(properties: [:], required: [])
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.deviceStatus) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.deviceStatus.rawValue,
                        description: "Get current device status like battery, thermal state, low power mode, and audio volume when available.",
                        parameters: .object(properties: [:], required: [])
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.memory) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.memory.rawValue,
                        description: "List, inspect, add, or delete structured memory entries in system memory or project memory. Projects marked as isolated cannot access system memory.",
                        parameters: .object(
                            properties: [
                                "action": .string(description: "Action to perform: list, view, add, or delete"),
                                "scope": .string(description: "Memory scope: auto, system, or project"),
                                "entryID": .string(description: "Specific entry identifier for view or delete"),
                                "title": .string(description: "Entry title for add, or alternate lookup key for view or delete"),
                                "content": .string(description: "Entry content for add")
                            ],
                            required: ["action", "scope"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.projectContext) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.projectContext.rawValue,
                        description: "Get the current project's status, summary, workspace file snapshot, and related project conversations for the active conversation.",
                        parameters: .object(properties: [:], required: [])
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.workspaceBrowser) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.workspaceBrowser.rawValue,
                        description: "List projects, list conversations across the workspace, or inspect a specific project or conversation from outside the current chat.",
                        parameters: .object(
                            properties: [
                                "action": .string(description: "Action to perform: list_projects, list_conversations, view_project, or view_conversation"),
                                "projectID": .string(description: "Specific project identifier for view_project or project-scoped conversation listing"),
                                "conversationID": .string(description: "Specific conversation identifier for view_conversation"),
                                "scope": .string(description: "Conversation scope: all, current_project, standalone, or project"),
                                "query": .string(description: "Optional search text to filter projects or conversations"),
                                "sortBy": .string(description: "Sort key such as updated, created, or title"),
                                "ascending": .boolean(description: "Whether to sort ascending"),
                                "limit": .integer(description: "Maximum number of items to return"),
                                "turnCount": .integer(description: "Number of recent turns to include when viewing a conversation")
                            ],
                            required: ["action"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.workspaceFileLink) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.workspaceFileLink.rawValue,
                        description: "Create a compact open-file widget for a valid local file path so the user can jump directly to it.",
                        parameters: .object(
                            properties: [
                                "path": .string(description: "Absolute file path, or a project-relative path when the current conversation belongs to a project"),
                                "title": .string(description: "Optional user-facing title for the file widget")
                            ],
                            required: ["path"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.renderMarkdownPDF) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.renderMarkdownPDF.rawValue,
                        description: "Render Markdown into a PDF file inside the current conversation's project workspace. Either provide markdown content directly or provide a project-relative Markdown file path so linked images can resolve from disk.",
                        parameters: .object(
                            properties: [
                                "outputPath": .string(description: "Project-relative PDF output path to write, such as exports/report.pdf"),
                                "markdown": .string(description: "Optional Markdown source content to render directly"),
                                "sourcePath": .string(description: "Optional project-relative Markdown file path to render from disk"),
                                "overwrite": .boolean(description: "Whether to overwrite an existing output file. Defaults to true")
                            ],
                            required: ["outputPath"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.listDirectory) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.listDirectory.rawValue,
                        description: "List files and folders inside the current conversation's project workspace. Paths are always relative to the project root.",
                        parameters: .object(
                            properties: [
                                "path": .string(description: "Optional project-relative directory path. Omit or pass an empty string for the project root.")
                            ],
                            required: []
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.findFiles) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.findFiles.rawValue,
                        description: "Find project files by glob-like pattern inside the current conversation's project workspace.",
                        parameters: .object(
                            properties: [
                                "pattern": .string(description: "Glob-like pattern such as *.md, Sources/*.swift, or **/*.json"),
                                "path": .string(description: "Optional project-relative directory path to search inside")
                            ],
                            required: ["pattern"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.findTextInFiles) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.findTextInFiles.rawValue,
                        description: "Search for plain text inside project files in the current conversation's project workspace.",
                        parameters: .object(
                            properties: [
                                "query": .string(description: "Plain text to search for"),
                                "path": .string(description: "Optional project-relative file or directory path to search inside"),
                                "limit": .integer(description: "Maximum number of matches to return")
                            ],
                            required: ["query"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.readFile) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.readFile.rawValue,
                        description: "Read a text file from the current conversation's project workspace with line numbers.",
                        parameters: .object(
                            properties: [
                                "path": .string(description: "Project-relative file path to read"),
                                "offset": .integer(description: "Optional 1-based starting line number"),
                                "limit": .integer(description: "Optional number of lines to read")
                            ],
                            required: ["path"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.createFolder) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.createFolder.rawValue,
                        description: "Create a folder inside the current conversation's project workspace.",
                        parameters: .object(
                            properties: [
                                "path": .string(description: "Project-relative folder path to create")
                            ],
                            required: ["path"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.createFile) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.createFile.rawValue,
                        description: "Create a new text file inside the current conversation's project workspace. Fails if the file already exists.",
                        parameters: .object(
                            properties: [
                                "path": .string(description: "Project-relative file path to create"),
                                "content": .string(description: "Full file contents to write")
                            ],
                            required: ["path", "content"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.editFile) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.editFile.rawValue,
                        description: "Replace the full contents of an existing text file inside the current conversation's project workspace.",
                        parameters: .object(
                            properties: [
                                "path": .string(description: "Project-relative file path to overwrite"),
                                "content": .string(description: "Full replacement file contents")
                            ],
                            required: ["path", "content"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.replaceString) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.replaceString.rawValue,
                        description: "Replace a specific string inside an existing project file in the current conversation's project workspace.",
                        parameters: .object(
                            properties: [
                                "path": .string(description: "Project-relative file path"),
                                "oldString": .string(description: "String to replace"),
                                "newString": .string(description: "Replacement string"),
                                "replaceAll": .boolean(description: "Whether to replace every occurrence instead of just the first match")
                            ],
                            required: ["path", "oldString", "newString"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.applyPatch) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.applyPatch.rawValue,
                        description: "Apply a unified diff patch to a single existing text file inside the current conversation's project workspace.",
                        parameters: .object(
                            properties: [
                                "path": .string(description: "Project-relative file path to patch"),
                                "patch": .string(description: "Unified diff hunk text for that single file")
                            ],
                            required: ["path", "patch"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.searchConversation) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.searchConversation.rawValue,
                        description: "Search the current conversation transcript.",
                        parameters: .object(
                            properties: [
                                "query": .string(description: "Search text to match"),
                                "limit": .integer(description: "Maximum number of matches")
                            ],
                            required: ["query", "limit"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.conversationContext) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.conversationContext.rawValue,
                        description: "Get recent conversation context and counts.",
                        parameters: .object(
                            properties: [
                                "turnCount": .integer(description: "Number of recent turns to include")
                            ],
                            required: ["turnCount"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.renameConversationTitle) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.renameConversationTitle.rawValue,
                        description: "Rename the current conversation with a concise better title.",
                        parameters: .object(
                            properties: [
                                "title": .string(description: "A concise replacement title")
                            ],
                            required: ["title"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.webRequest) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.webRequest.rawValue,
                        description: "Make a simple HTTP request like curl and return the response body.",
                        parameters: .object(
                            properties: [
                                "method": .string(description: "HTTP method like GET or POST"),
                                "url": .string(description: "Absolute URL to request"),
                                "body": .string(description: "Optional plain text request body")
                            ],
                            required: ["method", "url"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.localShellRuntime) {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.localShellRuntime.rawValue,
                        description: "Run one-shot local shell commands with permission controls. Prefer run_command and avoid interactive keystroke simulation unless absolutely necessary.",
                        parameters: .object(
                            properties: [
                                "action": .string(description: "Action to perform: run_command, read_terminal, list_sessions, interrupt_session, or terminate_session. Use run_command for almost all shell tasks."),
                                "command": .string(description: "Shell command to execute when action is run_command"),
                                "sessionID": .string(description: "Existing shell session identifier"),
                                "cursor": .integer(description: "Existing terminal cursor offset when action is read_terminal"),
                                "maxCharacters": .integer(description: "Maximum number of terminal characters to return"),
                                "waitForExit": .boolean(description: "Whether run_command should wait for completion before returning"),
                                "timeoutSeconds": .integer(description: "Optional timeout in seconds for run_command")
                            ],
                            required: ["action"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.appleReminders), AgentToolName.appleReminders.isSupportedOnCurrentPlatform {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.appleReminders.rawValue,
                        description: "Read and optionally update reminders from allowed Apple Reminders lists.",
                        parameters: .object(
                            properties: [
                                "action": .string(description: "Action to perform: list, create, or update"),
                                "reminderID": .string(description: "Existing reminder identifier for update"),
                                "title": .string(description: "Reminder title"),
                                "notes": .string(description: "Optional reminder notes"),
                                "listID": .string(description: "Target Reminders list identifier"),
                                "listName": .string(description: "Target Reminders list name"),
                                "dueDate": .string(description: "Optional due date in ISO 8601 or yyyy-MM-dd"),
                                "priority": .integer(description: "Priority from 0 to 9"),
                                "includeCompleted": .boolean(description: "Include completed reminders in list results"),
                                "completed": .boolean(description: "Mark reminder completed or incomplete on update"),
                                "limit": .integer(description: "Maximum number of reminders to return for list"),
                                "query": .string(description: "Optional title or notes query for list")
                            ],
                            required: ["action"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.appleCalendar), AgentToolName.appleCalendar.isSupportedOnCurrentPlatform {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.appleCalendar.rawValue,
                        description: "Read and optionally update events from allowed Apple Calendar calendars.",
                        parameters: .object(
                            properties: [
                                "action": .string(description: "Action to perform: list, create, or update"),
                                "eventID": .string(description: "Existing event identifier for update"),
                                "title": .string(description: "Event title"),
                                "notes": .string(description: "Optional event notes"),
                                "calendarID": .string(description: "Target calendar identifier"),
                                "calendarName": .string(description: "Target calendar name"),
                                "startDate": .string(description: "Start date in ISO 8601"),
                                "endDate": .string(description: "End date in ISO 8601"),
                                "location": .string(description: "Optional event location"),
                                "query": .string(description: "Optional title or notes query for list"),
                                "allDay": .boolean(description: "Whether the event lasts all day"),
                                "includePast": .boolean(description: "Whether to include past events"),
                                "limit": .integer(description: "Maximum number of events to return")
                            ],
                            required: ["action"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.appleWallet), AgentToolName.appleWallet.isSupportedOnCurrentPlatform {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.appleWallet.rawValue,
                        description: "Create and manage signed Apple Wallet passes from allowed templates.",
                        parameters: .object(
                            properties: [
                                "action": .string(description: "Action to perform"),
                                "passID": .string(description: "Existing pass identifier"),
                                "templateID": .string(description: "Template identifier to use"),
                                "title": .string(description: "Pass title"),
                                "subtitle": .string(description: "Pass subtitle"),
                                "content": .string(description: "Primary pass content"),
                                "auxiliaryText": .string(description: "Optional auxiliary text"),
                                "backContent": .string(description: "Optional back content"),
                                "qrCodeMessage": .string(description: "Optional QR or barcode payload"),
                                "barcodeFormat": .string(description: "Barcode format"),
                                "backgroundColorHex": .string(description: "Background color in hex"),
                                "foregroundColorHex": .string(description: "Foreground color in hex"),
                                "labelColorHex": .string(description: "Label color in hex"),
                                "expirationDate": .string(description: "Optional expiration date in ISO 8601"),
                                "relevantDate": .string(description: "Optional relevant date in ISO 8601"),
                                "sharingProhibited": .boolean(description: "Whether sharing is prohibited")
                            ],
                            required: ["action"]
                        )
                    )
                )
            )
        }
        if options.enabledToolNames.contains(.divingFishMaimai), AgentToolName.divingFishMaimai.isSupportedOnCurrentPlatform {
            definitions.append(
                OpenAIAgentToolDefinition(
                    type: "function",
                    function: .init(
                        name: AgentToolName.divingFishMaimai.rawValue,
                        description: "Check saved maimai account data and public player summaries from Diving Fish.",
                        parameters: .object(
                            properties: [
                                "action": .string(description: "Action to perform"),
                                "username": .string(description: "Player username"),
                                "qq": .string(description: "QQ identifier"),
                                "b50": .boolean(description: "Whether to fetch best-50 data"),
                                "titleQuery": .string(description: "Song title query"),
                                "songType": .string(description: "Song type filter"),
                                "levelLabel": .string(description: "Song level label filter"),
                                "limit": .integer(description: "Maximum number of songs to return"),
                                "sortBy": .string(description: "Sort key")
                            ],
                            required: ["action"]
                        )
                    )
                )
            )
        }

        return definitions
    }
}
