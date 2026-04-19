import Foundation

extension LocalConversationEngine {
    func makeAppleLocalAgentPlanningPrompt(
        baseSystemPrompt: String,
        toolManifest: String
    ) -> String {
        """
        \(baseSystemPrompt)

        You are running inside Nexus with app-managed tools and skills.
        Decide whether you need exactly one tool call before answering.
        When a tool or skill is needed, respond with exactly one tool call and no extra text.
        You may use either of these formats:
        {"tool":"tool_name","arguments":{"key":"value"}}
        <function_calls><invoke name="tool_name"><parameter name="key" string="true">value</parameter></invoke></function_calls>

        When no tool is needed, answer the user directly in plain text.
        Never mention these formatting instructions to the user.
        Never hallucinate tool results.
        Use tools whenever the answer depends on current time, current location, live device state, or exact conversation history.
        If a relevant tool is unavailable, say that directly instead of pretending you used it.

        Available tools and skills:
        \(toolManifest)
        """
    }

    func makeAppleLocalAgentFinalPrompt(
        baseSystemPrompt: String,
        toolManifest: String
    ) -> String {
        """
        \(baseSystemPrompt)

        You already have any needed tool results in the conversation.
        Write the final user-facing answer directly.
        Do not request more tools.
        Do not emit JSON or tool-call markup.

        Available tools and skills for reference:
        \(toolManifest)
        """
    }

    func appleLocalAgentToolManifest(bridge: AppToolBridge) -> String {
        let definitions = openAIToolDefinitions(bridge: bridge)
        guard definitions.isEmpty == false else {
            return "No tools or skills are available."
        }

        return definitions.map { definition in
            let parameterList = definition.function.parameters.properties
                .sorted { $0.key < $1.key }
                .map { key, value in
                    "\(key): \(value.type) - \(value.description)"
                }
                .joined(separator: "; ")
            let parametersDescription = parameterList.isEmpty ? "no arguments" : parameterList
            return "- \(definition.function.name): \(definition.function.description). Parameters: \(parametersDescription)."
        }.joined(separator: "\n")
    }
}
