import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct ReplaceStringTool: Tool {
    let name = AgentToolName.replaceString.rawValue
    let description = "Replace a specific string inside a project file in the current conversation's project workspace."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Project-relative file path")
        var path: String

        @Guide(description: "String to replace")
        var oldString: String

        @Guide(description: "Replacement string")
        var newString: String

        @Guide(description: "Whether to replace every occurrence")
        var replaceAll: Bool?
    }

    func call(arguments: Arguments) async throws -> String {
        await executeProjectFileTool(
            toolName: .replaceString,
            payload: [
                "path": arguments.path,
                "oldString": arguments.oldString,
                "newString": arguments.newString,
                "replaceAll": arguments.replaceAll
            ],
            request: .init(toolName: .replaceString, path: arguments.path, content: nil, pattern: nil, oldString: arguments.oldString, newString: arguments.newString, replaceAll: arguments.replaceAll, offset: nil, limit: nil, patch: nil),
            bridge: bridge,
            successSummary: AppLocalization.string("Replaced text in project file.", default: "Replaced text in project file.")
        )
    }
}
#endif
