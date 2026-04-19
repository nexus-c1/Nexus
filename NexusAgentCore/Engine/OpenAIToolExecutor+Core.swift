import Foundation

extension LocalConversationEngine {
    func executeOpenAIToolCall(_ toolCall: OpenAIAgentToolCall, bridge: AppToolBridge) async throws -> String {
        guard toolCall.type == "function" else {
            throw ModelServiceError.httpFailure(
                0,
                "Unsupported OpenAI-compatible tool call type: \(toolCall.type)"
            )
        }

        let function = toolCall.function
        let dictionary = try openAIToolArgumentsDictionary(from: function.arguments)
        return try await executeToolCall(named: function.name, arguments: dictionary, bridge: bridge)
    }

    func executeToolCall(
        named functionName: String,
        arguments dictionary: [String: Any],
        bridge: AppToolBridge
    ) async throws -> String {
        if isReadSkillToolIdentifier(functionName) {
            return try await executeReadSkillTool(arguments: dictionary, bridge: bridge)
        }

        guard let toolName = AgentToolName.resolve(functionName) else {
            throw ModelServiceError.httpFailure(0, "Unsupported tool call: \(functionName)")
        }
        guard bridge.toolConfiguration.isEnabled(toolName) else {
            throw ModelServiceError.httpFailure(0, "Tool is disabled: \(functionName)")
        }

        switch toolName {
        case .currentDateTime, .currentLocation, .deviceStatus, .memory, .projectContext, .webRequest, .localShellRuntime, .divingFishMaimai:
            return try await executeSystemTool(toolName, arguments: dictionary, bridge: bridge)
        case .workspaceBrowser, .workspaceFileLink:
            return try await executeWorkspaceTool(toolName, arguments: dictionary, bridge: bridge)
        case .renderMarkdownPDF, .listDirectory, .findFiles, .findTextInFiles, .readFile, .createFolder, .createFile, .editFile, .replaceString, .applyPatch:
            return try await executeProjectFileToolCall(toolName, arguments: dictionary, bridge: bridge)
        case .searchConversation, .conversationContext, .renameConversationTitle:
            return try await executeConversationTool(toolName, arguments: dictionary, bridge: bridge)
        case .appleReminders, .appleCalendar, .appleWallet:
            return try await executeAppleTool(toolName, arguments: dictionary, bridge: bridge)
        }
    }

    func openAIToolArgumentsDictionary(from rawArguments: String) throws -> [String: Any] {
        let normalized = rawArguments.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.isEmpty {
            return [:]
        }
        let argumentsData = Data(rawArguments.utf8)
        let argumentsObject = try JSONSerialization.jsonObject(with: argumentsData, options: [])
        return argumentsObject as? [String: Any] ?? [:]
    }

    private func executeReadSkillTool(arguments dictionary: [String: Any], bridge: AppToolBridge) async throws -> String {
        try await ReadSkillTool(bridge: bridge).call(
            arguments: .init(
                skillName: dictionary["skillName"] as? String
                    ?? dictionary["skill_name"] as? String
                    ?? dictionary["name"] as? String
                    ?? ""
            )
        )
    }
}
