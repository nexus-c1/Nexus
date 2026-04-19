import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct CreateFolderTool: Tool {
    let name = AgentToolName.createFolder.rawValue
    let description = "Create a folder inside the current conversation's project workspace."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Project-relative folder path to create")
        var path: String
    }

    func call(arguments: Arguments) async throws -> String {
        await executeProjectFileTool(
            toolName: .createFolder,
            payload: ["path": arguments.path],
            request: .init(toolName: .createFolder, path: arguments.path, content: nil, pattern: nil, oldString: nil, newString: nil, replaceAll: nil, offset: nil, limit: nil, patch: nil),
            bridge: bridge,
            successSummary: AppLocalization.string("Created project folder.", default: "Created project folder.")
        )
    }
}
#endif
