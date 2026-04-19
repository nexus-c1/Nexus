import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct RenameConversationTitleTool: Tool {
    let name = AgentToolName.renameConversationTitle.rawValue
    let description = "Rename the current conversation when a better short title is clear."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "A concise replacement title")
        var title: String
    }

    func call(arguments: Arguments) async throws -> String {
        let inputJSON = try JSONSerialization.data(
            withJSONObject: ["title": arguments.title],
            options: [.sortedKeys]
        )
        let toolCallID = try? await bridge.startToolCall(name: name, inputJSON: inputJSON)
        do {
            let appliedTitle = try await bridge.renameConversation(to: arguments.title)
            let output = "Conversation renamed to: \(appliedTitle)"
            let outputJSON = try JSONSerialization.data(withJSONObject: ["value": output], options: [.sortedKeys])
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: appliedTitle
                )
            }
            return output
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .renameConversationTitle,
                fallbackReason: "Please choose another title or try again.",
                error: error
            )
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .failed,
                    outputJSON: nil,
                    errorCode: failure.code,
                    errorText: failure.message,
                    resultSummary: nil
                )
            }
            return failure.message
        }
    }
}
#endif
