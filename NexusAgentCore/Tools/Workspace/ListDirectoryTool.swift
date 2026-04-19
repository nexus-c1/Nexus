import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct ListDirectoryTool: Tool {
    let name = AgentToolName.listDirectory.rawValue
    let description = "List files and folders inside the current conversation's project workspace."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Optional project-relative directory path. Leave empty for the project root.")
        var path: String?
    }

    func call(arguments: Arguments) async throws -> String {
        await executeProjectFileTool(
            toolName: .listDirectory,
            payload: ["path": arguments.path],
            request: .init(toolName: .listDirectory, path: arguments.path, content: nil, pattern: nil, oldString: nil, newString: nil, replaceAll: nil, offset: nil, limit: nil, patch: nil),
            bridge: bridge,
            successSummary: AppLocalization.string("Listed project directory.", default: "Listed project directory.")
        )
    }
}
#endif
