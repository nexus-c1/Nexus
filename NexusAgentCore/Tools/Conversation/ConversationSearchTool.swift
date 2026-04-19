import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct ConversationSearchTool: Tool {
    let name = AgentToolName.searchConversation.rawValue
    let description = "Search the current conversation transcript."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Search text to match")
        var query: String

        @Guide(description: "Maximum number of matches", .range(1...8))
        var limit: Int
    }

    func call(arguments: Arguments) async throws -> String {
        let toolCallID = try? await bridge.startToolCall(
            name: name,
            inputJSON: try JSONSerialization.data(
                withJSONObject: [
                    "query": arguments.query,
                    "limit": arguments.limit,
                ],
                options: [.sortedKeys]
            )
        )
        do {
            let transcript = await bridge.transcript()
            let query = arguments.query.trimmingCharacters(in: .whitespacesAndNewlines)
            let matches = transcript
                .filter { query.isEmpty == false && $0.text.localizedCaseInsensitiveContains(query) }
                .prefix(max(arguments.limit, 1))
                .map { entry in
                    "\(entry.roleLabel): \(entry.text)"
                }

            let output = matches.isEmpty ? "No matching transcript entries." : matches.joined(separator: "\n")
            let outputJSON = try JSONSerialization.data(withJSONObject: ["value": output], options: [.sortedKeys])
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: String(output.prefix(240))
                )
            }
            return output
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .searchConversation,
                fallbackReason: "Please try a simpler query.",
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

struct WorkspaceBrowserTool: Tool {
    let name = AgentToolName.workspaceBrowser.rawValue
    let description = "Browse projects and conversations outside the current chat."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Action to perform: list_projects, list_conversations, view_project, or view_conversation")
        var action: String

        @Guide(description: "Specific project identifier")
        var projectID: String?

        @Guide(description: "Specific conversation identifier")
        var conversationID: String?

        @Guide(description: "Conversation scope: all, current_project, standalone, or project")
        var scope: String?

        @Guide(description: "Optional filter text")
        var query: String?

        @Guide(description: "Sort key such as updated, created, or title")
        var sortBy: String?

        @Guide(description: "Whether to sort ascending")
        var ascending: Bool?

        @Guide(description: "Maximum number of items to return", .range(1...50))
        var limit: Int?

        @Guide(description: "Recent turn count when viewing a conversation", .range(1...20))
        var turnCount: Int?
    }

    func call(arguments: Arguments) async throws -> String {
        let payload = try JSONSerialization.data(
            withJSONObject: [
                "action": arguments.action,
                "projectID": arguments.projectID as Any,
                "conversationID": arguments.conversationID as Any,
                "scope": arguments.scope as Any,
                "query": arguments.query as Any,
                "sortBy": arguments.sortBy as Any,
                "ascending": arguments.ascending as Any,
                "limit": arguments.limit as Any,
                "turnCount": arguments.turnCount as Any,
            ].compactMapValues { $0 },
            options: [.sortedKeys]
        )
        let toolCallID = try? await bridge.startToolCall(name: name, inputJSON: payload)
        do {
            let output = try await bridge.workspaceBrowser(
                action: arguments.action,
                projectID: arguments.projectID,
                conversationID: arguments.conversationID,
                scope: arguments.scope,
                query: arguments.query,
                sortBy: arguments.sortBy,
                ascending: arguments.ascending,
                limit: arguments.limit,
                turnCount: arguments.turnCount
            )
            let outputJSON = try JSONSerialization.data(withJSONObject: ["value": output], options: [.sortedKeys])
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: "Workspace browse action completed."
                )
            }
            return output
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .workspaceBrowser,
                fallbackReason: "Try a smaller limit or check the selected project or conversation identifier.",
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
