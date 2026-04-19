import Foundation
#if canImport(FoundationModels)
import FoundationModels

func executeProjectFileTool(
    toolName: AgentToolName,
    payload: [String: Any?],
    request: ProjectFileToolRequest,
    bridge: AppToolBridge,
    successSummary: String
) async -> String {
    let inputJSON = try? JSONSerialization.data(
        withJSONObject: payload.compactMapValues { $0 },
        options: [.sortedKeys]
    )
    let toolCallID: UUID?
    if let inputJSON {
        toolCallID = try? await bridge.startToolCall(name: toolName.rawValue, inputJSON: inputJSON)
    } else {
        toolCallID = nil
    }

    do {
        let output = try await bridge.projectFile(request)
        let outputJSON = try JSONSerialization.data(withJSONObject: ["value": output], options: [.sortedKeys])
        if let toolCallID {
            try? await bridge.completeToolCall(
                id: toolCallID,
                status: .completed,
                outputJSON: outputJSON,
                errorCode: nil,
                errorText: nil,
                resultSummary: successSummary
            )
        }
        return output
    } catch {
        let failure = makeAgentToolFailure(
            toolName: toolName,
            fallbackReason: AppLocalization.string(
                "Check that the current conversation has a project and the requested project-relative path is valid.",
                default: "Check that the current conversation has a project and the requested project-relative path is valid."
            ),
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
#endif
