import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct CreateProjectFileTool: Tool {
    let name = AgentToolName.createFile.rawValue
    let description = "Create a new text file inside the current conversation's project workspace."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Project-relative file path to create")
        var path: String

        @Guide(description: "Full file contents to write")
        var content: String
    }

    func call(arguments: Arguments) async throws -> String {
        await executeProjectFileTool(
            toolName: .createFile,
            payload: ["path": arguments.path, "content": arguments.content],
            request: .init(toolName: .createFile, path: arguments.path, content: arguments.content, pattern: nil, oldString: nil, newString: nil, replaceAll: nil, offset: nil, limit: nil, patch: nil),
            bridge: bridge,
            successSummary: AppLocalization.string("Created project file.", default: "Created project file.")
        )
    }
}
#endif
