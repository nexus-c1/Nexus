import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct ConversationContextTool: Tool {
    let name = AgentToolName.conversationContext.rawValue
    let description = "Get recent conversation context and counts."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Number of recent turns to include", .range(1...12))
        var turnCount: Int
    }

    func call(arguments: Arguments) async throws -> String {
        let toolCallID = try? await bridge.startToolCall(
            name: name,
            inputJSON: try JSONSerialization.data(
                withJSONObject: ["turnCount": arguments.turnCount],
                options: [.sortedKeys]
            )
        )
        do {
            let transcript = await bridge.transcript()
            let recentTurns = transcript.suffix(max(arguments.turnCount, 1))
            let recentText = recentTurns.map { entry in
                "\(entry.roleLabel): \(entry.text)"
            }.joined(separator: "\n")
            let output = """
            Conversation turns: \(transcript.count)
            Recent context:
            \(recentText.isEmpty ? "No transcript context." : recentText)
            """
            let outputJSON = try JSONSerialization.data(withJSONObject: ["value": output], options: [.sortedKeys])
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: "Provided \(recentTurns.count) recent turns."
                )
            }
            return output
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .conversationContext,
                fallbackReason: "Please try again.",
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

struct ProjectContextTool: Tool {
    let name = AgentToolName.projectContext.rawValue
    let description = "Get the current project's status, summary, file snapshot, and related conversations."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {}

    func call(arguments _: Arguments) async throws -> String {
        let toolCallID = try? await bridge.startToolCall(
            name: name,
            inputJSON: try JSONSerialization.data(withJSONObject: [:], options: [.sortedKeys])
        )
        do {
            let output = try await bridge.projectContext()
            let outputJSON = try JSONSerialization.data(withJSONObject: ["value": output], options: [.sortedKeys])
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: "Loaded current project context."
                )
            }
            return output
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .projectContext,
                fallbackReason: "Please try again.",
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

struct MemoryTool: Tool {
    let name = AgentToolName.memory.rawValue
    let description = "List, view, add, or delete structured memory entries for the current conversation scope."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Action to perform: list, view, add, or delete")
        var action: String

        @Guide(description: "Scope to target: auto, system, or project")
        var scope: String

        @Guide(description: "Specific memory entry identifier for view or delete")
        var entryID: String?

        @Guide(description: "Memory entry title for add, or as an alternate lookup key for view or delete")
        var title: String?

        @Guide(description: "Memory entry content for add")
        var content: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let payload: [String: Any?] = [
            "action": arguments.action,
            "scope": arguments.scope,
            "entryID": arguments.entryID,
            "title": arguments.title,
            "content": arguments.content,
        ]
        let toolCallID = try? await bridge.startToolCall(
            name: name,
            inputJSON: try JSONSerialization.data(withJSONObject: payload.compactMapValues { $0 }, options: [.sortedKeys])
        )
        do {
            let output = try await bridge.memory(
                action: arguments.action,
                scope: arguments.scope,
                entryID: arguments.entryID,
                title: arguments.title,
                content: arguments.content
            )
            let outputJSON = try JSONSerialization.data(withJSONObject: ["value": output], options: [.sortedKeys])
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: "Memory action completed."
                )
            }
            return output
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .memory,
                fallbackReason: "Please check the requested memory scope and content, then try again.",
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
