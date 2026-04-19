import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct EditProjectFileTool: Tool {
    let name = AgentToolName.editFile.rawValue
    let description = "Replace the full contents of an existing text file inside the current conversation's project workspace."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Project-relative file path to overwrite")
        var path: String

        @Guide(description: "Full replacement file contents")
        var content: String
    }

    func call(arguments: Arguments) async throws -> String {
        await executeProjectFileTool(
            toolName: .editFile,
            payload: ["path": arguments.path, "content": arguments.content],
            request: .init(toolName: .editFile, path: arguments.path, content: arguments.content, pattern: nil, oldString: nil, newString: nil, replaceAll: nil, offset: nil, limit: nil, patch: nil),
            bridge: bridge,
            successSummary: AppLocalization.string("Updated project file.", default: "Updated project file.")
        )
    }
}
#endif
