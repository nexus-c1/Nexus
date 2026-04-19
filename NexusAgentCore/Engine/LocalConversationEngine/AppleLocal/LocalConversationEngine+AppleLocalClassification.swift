import Foundation

extension LocalConversationEngine {
    func isOpenAIResponseMessageEmpty(_ message: OpenAIAgentResponseMessage) -> Bool {
        let content = message.content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let reasoning = message.reasoningContent?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hasToolCalls = message.toolCalls?.isEmpty == false
        return content.isEmpty && reasoning.isEmpty && !hasToolCalls
    }

    struct AppleLocalToolInvocation {
        let name: String
        let arguments: [String: Any]

        var argumentsJSON: String {
            guard JSONSerialization.isValidJSONObject(arguments),
                  let data = try? JSONSerialization.data(withJSONObject: arguments, options: [.sortedKeys]),
                  let string = String(data: data, encoding: .utf8) else {
                return "{}"
            }
            return string
        }
    }

    enum AssistantSemanticClassification {
        case structuredToolCalls([OpenAIAgentToolCall])
        case rawToolCall(AppleLocalToolInvocation)
        case finalAnswer
        case reasoningOnly
        case empty
    }

    struct AssistantSemanticState {
        let reasoningText: String
        let visibleText: String
        let classification: AssistantSemanticClassification
    }

    func classifyOpenAIResponseMessage(
        _ message: OpenAIAgentResponseMessage
    ) throws -> AssistantSemanticState {
        try classifyAssistantSemanticState(
            rawContent: message.content ?? "",
            reasoningText: message.reasoningContent ?? "",
            toolCalls: message.toolCalls
        )
    }

    func classifyAssistantStreamContent(
        rawContent: String,
        reasoningText: String
    ) throws -> AssistantSemanticState {
        try classifyAssistantSemanticState(
            rawContent: rawContent,
            reasoningText: reasoningText,
            toolCalls: nil
        )
    }

    func classifyPlainAssistantResponse(
        _ rawResponse: String
    ) throws -> AssistantSemanticState {
        try classifyAssistantSemanticState(
            rawContent: rawResponse,
            reasoningText: "",
            toolCalls: nil
        )
    }

    func classifyAssistantSemanticState(
        rawContent: String,
        reasoningText: String,
        toolCalls: [OpenAIAgentToolCall]?
    ) throws -> AssistantSemanticState {
        let trimmedReasoning = reasoningText.trimmingCharacters(in: .whitespacesAndNewlines)
        let visibleText = sanitizedAssistantVisibleText(from: rawContent)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let toolCalls, toolCalls.isEmpty == false {
            return AssistantSemanticState(
                reasoningText: trimmedReasoning,
                visibleText: visibleText,
                classification: .structuredToolCalls(toolCalls)
            )
        }

        if let rawToolInvocation = try parseAppleLocalToolInvocation(from: rawContent) {
            return AssistantSemanticState(
                reasoningText: trimmedReasoning,
                visibleText: visibleText,
                classification: .rawToolCall(rawToolInvocation)
            )
        }

        if visibleText.isEmpty == false {
            return AssistantSemanticState(
                reasoningText: trimmedReasoning,
                visibleText: visibleText,
                classification: .finalAnswer
            )
        }

        if trimmedReasoning.isEmpty == false {
            return AssistantSemanticState(
                reasoningText: trimmedReasoning,
                visibleText: "",
                classification: .reasoningOnly
            )
        }

        return AssistantSemanticState(
            reasoningText: "",
            visibleText: "",
            classification: .empty
        )
    }

    func _testingParseAppleLocalToolInvocation(from rawResponse: String) throws -> (name: String, arguments: [String: Any])? {
        guard let invocation = try parseAppleLocalToolInvocation(from: rawResponse) else {
            return nil
        }
        return (invocation.name, invocation.arguments)
    }

    func _testingSanitizedAssistantVisibleText(from rawText: String) -> String {
        sanitizedAssistantVisibleText(from: rawText)
    }

    func _testingClassifyAssistantResponse(
        rawContent: String,
        reasoningText: String,
        toolCalls: [OpenAIAgentToolCall]?
    ) throws -> (kind: String, visibleText: String, reasoningText: String) {
        let state = try classifyAssistantSemanticState(
            rawContent: rawContent,
            reasoningText: reasoningText,
            toolCalls: toolCalls
        )
        let kind: String = switch state.classification {
        case .structuredToolCalls:
            "structured_tool_calls"
        case .rawToolCall(let invocation):
            "raw_tool_call:\(invocation.name)"
        case .finalAnswer:
            "final_answer"
        case .reasoningOnly:
            "reasoning_only"
        case .empty:
            "empty"
        }
        return (kind, state.visibleText, state.reasoningText)
    }

    func _testingIsOpenAIResponseMessageEmpty(_ message: OpenAIAgentResponseMessage) -> Bool {
        isOpenAIResponseMessageEmpty(message)
    }
}
