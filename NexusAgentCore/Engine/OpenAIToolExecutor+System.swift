import Foundation

extension LocalConversationEngine {
    func executeSystemTool(
        _ toolName: AgentToolName,
        arguments dictionary: [String: Any],
        bridge: AppToolBridge
    ) async throws -> String {
        switch toolName {
        case .currentDateTime:
            return try await CurrentDateTimeTool(bridge: bridge).call(arguments: .init())
        case .currentLocation:
#if os(macOS)
            throw ModelServiceError.httpFailure(0, "Current location is unavailable on macOS.")
#else
            return try await CurrentLocationTool(bridge: bridge).call(arguments: .init())
#endif
        case .deviceStatus:
            return try await DeviceStatusTool(bridge: bridge).call(arguments: .init())
        case .memory:
            return try await MemoryTool(bridge: bridge).call(
                arguments: .init(
                    action: dictionary["action"] as? String ?? "list",
                    scope: dictionary["scope"] as? String ?? "auto",
                    entryID: dictionary["entryID"] as? String ?? dictionary["entry_id"] as? String,
                    title: dictionary["title"] as? String,
                    content: dictionary["content"] as? String
                )
            )
        case .projectContext:
            return try await ProjectContextTool(bridge: bridge).call(arguments: .init())
        case .webRequest:
            return try await WebRequestTool(bridge: bridge).call(
                arguments: .init(
                    method: dictionary["method"] as? String ?? "GET",
                    url: dictionary["url"] as? String ?? "",
                    body: dictionary["body"] as? String
                )
            )
        case .localShellRuntime:
            return try await LocalShellRuntimeTool(bridge: bridge).call(
                arguments: .init(
                    action: dictionary["action"] as? String ?? "create_session",
                    command: dictionary["command"] as? String,
                    input: dictionary["input"] as? String ?? dictionary["command"] as? String,
                    sessionID: dictionary["sessionID"] as? String ?? dictionary["session_id"] as? String,
                    cursor: dictionary["cursor"] as? Int,
                    maxCharacters: dictionary["maxCharacters"] as? Int ?? dictionary["max_characters"] as? Int,
                    title: dictionary["title"] as? String,
                    waitForExit: dictionary["waitForExit"] as? Bool ?? dictionary["wait_for_exit"] as? Bool,
                    timeoutSeconds: dictionary["timeoutSeconds"] as? Int ?? dictionary["timeout_seconds"] as? Int
                )
            )
        case .divingFishMaimai:
            return try await DivingFishMaimaiTool(bridge: bridge).call(
                arguments: .init(
                    action: dictionary["action"] as? String ?? "",
                    username: dictionary["username"] as? String,
                    qq: dictionary["qq"] as? String,
                    b50: dictionary["b50"] as? Bool,
                    titleQuery: dictionary["titleQuery"] as? String ?? dictionary["title_query"] as? String,
                    songType: dictionary["songType"] as? String ?? dictionary["song_type"] as? String,
                    levelLabel: dictionary["levelLabel"] as? String ?? dictionary["level_label"] as? String,
                    limit: dictionary["limit"] as? Int,
                    sortBy: dictionary["sortBy"] as? String ?? dictionary["sort_by"] as? String
                )
            )
        default:
            throw ModelServiceError.httpFailure(0, "Unsupported system tool: \(toolName.rawValue)")
        }
    }
}
