import Foundation

extension LocalConversationEngine {
    func makeOpenAIAgentMessages(for request: ModelGenerationRequest) -> [OpenAIAgentMessage] {
        let systemPrompt = """
        \(request.systemPrompt)

        Never emit raw tool-call markup, XML, DSML, or pseudo-function syntax in assistant text.
        Only use the declared tool-calling interface exposed by the model API.
        Never describe a tool call before making it. Do not output filler such as “let me check tools” or similar preambles.
        If a skill mentions a capability that is not actually available as a declared tool, explain that limitation briefly instead of inventing a tool call.
        For local shell work, use localShellRuntime with action run_command for normal commands.
        Do not simulate terminal keystrokes with create_session or send_input for simple shell requests.
        When the conversation has project file tools enabled, prefer those tools for reading or editing files inside the active project instead of using shell commands.
        """

        var messages = [OpenAIAgentMessage(role: "system", content: systemPrompt, toolCalls: nil, toolCallID: nil)]
        messages.append(
            contentsOf: request.additionalSystemMessages.map {
                OpenAIAgentMessage(role: "system", content: $0, toolCalls: nil, toolCallID: nil)
            }
        )
        messages.append(
            contentsOf: request.transcript.map { turn in
                OpenAIAgentMessage(
                    role: openAICompatibleRole(for: turn.role),
                    content: turn.displayText,
                    toolCalls: nil,
                    toolCallID: nil
                )
            }
        )

        let normalizedInput = request.normalizedInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalizedInput.isEmpty == false {
            if request.imageParts.isEmpty {
                messages.append(OpenAIAgentMessage(role: "user", content: normalizedInput, toolCalls: nil, toolCallID: nil))
            } else {
                messages.append(OpenAIAgentMessage(role: "user", content: normalizedInput, imageParts: request.imageParts, toolCalls: nil, toolCallID: nil))
            }
        }
        return messages
    }
}
