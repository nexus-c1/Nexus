import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct CurrentDateTimeTool: Tool {
    let name = AgentToolName.currentDateTime.rawValue
    let description = "Get the current local date and time."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        let toolCallID = try? await bridge.startToolCall(
            name: name,
            inputJSON: try JSONSerialization.data(withJSONObject: [:], options: [.sortedKeys])
        )
        do {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let output = formatter.string(from: .now)
            let outputJSON = try JSONSerialization.data(withJSONObject: ["value": output], options: [.sortedKeys])
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: output
                )
            }
            return output
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .currentDateTime,
                fallbackReason: "Please try again.",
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
