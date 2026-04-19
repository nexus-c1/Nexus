import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct ApplyPatchTool: Tool {
    let name = AgentToolName.applyPatch.rawValue
    let description = "Apply a unified diff patch to a single file in the current conversation's project workspace."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Project-relative file path to patch")
        var path: String

        @Guide(description: "Unified diff hunk text for a single file")
        var patch: String
    }

    func call(arguments: Arguments) async throws -> String {
        await executeProjectFileTool(
            toolName: .applyPatch,
            payload: ["path": arguments.path, "patch": arguments.patch],
            request: .init(toolName: .applyPatch, path: arguments.path, content: nil, pattern: nil, oldString: nil, newString: nil, replaceAll: nil, offset: nil, limit: nil, patch: arguments.patch),
            bridge: bridge,
            successSummary: AppLocalization.string("Applied patch to project file.", default: "Applied patch to project file.")
        )
    }
}
#endif
