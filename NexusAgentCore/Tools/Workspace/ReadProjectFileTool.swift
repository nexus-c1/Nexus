import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct ReadProjectFileTool: Tool {
    let name = AgentToolName.readFile.rawValue
    let description = "Read a text file from the current conversation's project workspace."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Project-relative file path to read")
        var path: String

        @Guide(description: "Optional 1-based line number to start reading from")
        var offset: Int?

        @Guide(description: "Optional number of lines to read", .range(1...1000))
        var limit: Int
    }

    func call(arguments: Arguments) async throws -> String {
        await executeProjectFileTool(
            toolName: .readFile,
            payload: ["path": arguments.path, "offset": arguments.offset, "limit": arguments.limit],
            request: .init(toolName: .readFile, path: arguments.path, content: nil, pattern: nil, oldString: nil, newString: nil, replaceAll: nil, offset: arguments.offset, limit: arguments.limit, patch: nil),
            bridge: bridge,
            successSummary: AppLocalization.string("Read project file.", default: "Read project file.")
        )
    }
}
#endif
