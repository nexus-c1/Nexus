import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct FindTextInFilesTool: Tool {
    let name = AgentToolName.findTextInFiles.rawValue
    let description = "Search for text inside files in the current conversation's project workspace."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Plain text to search for")
        var query: String

        @Guide(description: "Optional project-relative file or directory path to search inside")
        var path: String?

        @Guide(description: "Maximum number of matches to return", .range(1...100))
        var limit: Int
    }

    func call(arguments: Arguments) async throws -> String {
        await executeProjectFileTool(
            toolName: .findTextInFiles,
            payload: ["query": arguments.query, "path": arguments.path, "limit": arguments.limit],
            request: .init(toolName: .findTextInFiles, path: arguments.path, content: nil, pattern: arguments.query, oldString: nil, newString: nil, replaceAll: nil, offset: nil, limit: arguments.limit, patch: nil),
            bridge: bridge,
            successSummary: AppLocalization.string("Searched project files.", default: "Searched project files.")
        )
    }
}
#endif
