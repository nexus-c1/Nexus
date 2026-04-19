import Foundation

extension LocalConversationEngine {
    func executeConversationTool(
        _ toolName: AgentToolName,
        arguments dictionary: [String: Any],
        bridge: AppToolBridge
    ) async throws -> String {
        switch toolName {
        case .searchConversation:
            return try await ConversationSearchTool(bridge: bridge).call(
                arguments: .init(
                    query: dictionary["query"] as? String ?? "",
                    limit: dictionary["limit"] as? Int ?? bridge.toolConfiguration.conversationSearchDefaultLimit
                )
            )
        case .conversationContext:
            return try await ConversationContextTool(bridge: bridge).call(
                arguments: .init(
                    turnCount: dictionary["turnCount"] as? Int ?? bridge.toolConfiguration.conversationContextDefaultTurnCount
                )
            )
        case .renameConversationTitle:
            return try await RenameConversationTitleTool(bridge: bridge).call(
                arguments: .init(
                    title: dictionary["title"] as? String ?? ""
                )
            )
        default:
            throw ModelServiceError.httpFailure(0, "Unsupported conversation tool: \(toolName.rawValue)")
        }
    }
}
