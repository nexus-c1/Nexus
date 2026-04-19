import Foundation

extension LocalConversationEngine {
    func openAICompatibleRole(for role: TurnRole) -> String {
        switch role {
        case .user:
            "user"
        case .assistant:
            "assistant"
        case .system:
            "system"
        case .tool:
            "tool"
        }
    }
}
