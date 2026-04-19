import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct WorkspaceFileLinkTool: Tool {
    let name = AgentToolName.workspaceFileLink.rawValue
    let description = "Create a compact open-file widget for a valid local file path so the user can jump directly to it."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Absolute file path, or a project-relative path when the current conversation belongs to a project")
        var path: String

        @Guide(description: "Optional user-facing title for the file widget")
        var title: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let payload: [String: Any?] = [
            "path": arguments.path,
            "title": arguments.title
        ]
        let toolCallID = try? await bridge.startToolCall(
            name: name,
            inputJSON: try JSONSerialization.data(withJSONObject: payload.compactMapValues { $0 }, options: [.sortedKeys])
        )
        do {
            let output = try await bridge.workspaceFileLink(path: arguments.path, title: arguments.title)
            let outputData = Data(output.utf8)
            let dictionary = (try? JSONSerialization.jsonObject(with: outputData, options: [])) as? [String: Any]
            let files = dictionary?["files"] as? [[String: Any]] ?? []
            let summary = files.isEmpty
                ? nil
                : AppLocalization.string("Prepared file link.", default: "Prepared file link.")
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: outputData,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: summary
                )
            }
            return output
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .workspaceFileLink,
                fallbackReason: "Please try again with a valid file path.",
                error: error
            )
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .failed,
                    outputJSON: nil,
                    errorCode: failure.code,
                    errorText: failure.message,
                    resultSummary: nil
                )
            }
            return failure.message
        }
    }
}
#endif
