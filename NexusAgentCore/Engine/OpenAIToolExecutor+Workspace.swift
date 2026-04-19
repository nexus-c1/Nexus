import Foundation

extension LocalConversationEngine {
    func executeWorkspaceTool(
        _ toolName: AgentToolName,
        arguments dictionary: [String: Any],
        bridge: AppToolBridge
    ) async throws -> String {
        switch toolName {
        case .workspaceBrowser:
            return try await WorkspaceBrowserTool(bridge: bridge).call(
                arguments: .init(
                    action: dictionary["action"] as? String ?? "list_projects",
                    projectID: dictionary["projectID"] as? String ?? dictionary["project_id"] as? String,
                    conversationID: dictionary["conversationID"] as? String ?? dictionary["conversation_id"] as? String,
                    scope: dictionary["scope"] as? String,
                    query: dictionary["query"] as? String,
                    sortBy: dictionary["sortBy"] as? String ?? dictionary["sort_by"] as? String,
                    ascending: dictionary["ascending"] as? Bool,
                    limit: dictionary["limit"] as? Int,
                    turnCount: dictionary["turnCount"] as? Int ?? dictionary["turn_count"] as? Int
                )
            )
        case .workspaceFileLink:
            return try await WorkspaceFileLinkTool(bridge: bridge).call(
                arguments: .init(
                    path: dictionary["path"] as? String ?? "",
                    title: dictionary["title"] as? String
                )
            )
        default:
            throw ModelServiceError.httpFailure(0, "Unsupported workspace tool: \(toolName.rawValue)")
        }
    }
}
