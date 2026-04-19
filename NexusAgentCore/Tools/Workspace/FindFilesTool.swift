import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct FindFilesTool: Tool {
    let name = AgentToolName.findFiles.rawValue
    let description = "Find files inside the current conversation's project workspace by glob-like pattern."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Glob-like pattern such as *.md or **/*.swift")
        var pattern: String

        @Guide(description: "Optional project-relative directory path to search inside")
        var path: String?
    }

    func call(arguments: Arguments) async throws -> String {
        await executeProjectFileTool(
            toolName: .findFiles,
            payload: ["pattern": arguments.pattern, "path": arguments.path],
            request: .init(toolName: .findFiles, path: arguments.path, content: nil, pattern: arguments.pattern, oldString: nil, newString: nil, replaceAll: nil, offset: nil, limit: nil, patch: nil),
            bridge: bridge,
            successSummary: AppLocalization.string("Found matching project files.", default: "Found matching project files.")
        )
    }
}
#endif
