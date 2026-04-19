import Foundation

extension LocalConversationEngine {
    func openAIToolDefinitions(bridge: AppToolBridge) -> [OpenAIAgentToolDefinition] {
        guard bridge.toolConfiguration.hasEnabledTools || bridge.skillConfiguration.hasEnabledSkills else {
            return []
        }

        let enabledToolNames = Set(
            AgentToolName.allCases.filter {
                bridge.toolConfiguration.isEnabled($0) && $0.isSupportedOnCurrentPlatform
            }
        )

        return OpenAIToolDefinitionCatalog.makeDefinitions(
            options: .init(
                enabledToolNames: enabledToolNames,
                includeSkills: bridge.skillConfiguration.hasEnabledSkills,
                skillToolName: ReadSkillTool.toolName
            )
        )
    }
}
