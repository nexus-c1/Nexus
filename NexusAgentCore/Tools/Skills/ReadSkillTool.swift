import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct ReadSkillTool: Tool {
    static let toolName = "read_skill"

    let name = Self.toolName
    let description = "Read the full contents of an available skill by name."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "The skill name to load")
        var skillName: String
    }

    func call(arguments: Arguments) async throws -> String {
        let requestObject: [String: Any] = [
            "skillName": arguments.skillName,
        ]
        let inputJSON = try JSONSerialization.data(withJSONObject: requestObject, options: [.sortedKeys])
        let toolCallID = try? await bridge.startToolCall(name: name, inputJSON: inputJSON)

        do {
            let output = try await bridge.readSkill(named: arguments.skillName)
            let outputJSON = try JSONSerialization.data(withJSONObject: ["value": output], options: [.sortedKeys])
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: arguments.skillName
                )
            }
            return output
        } catch {
            let message = error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? AppLocalization.string("I couldn't load that skill right now.", default: "I couldn't load that skill right now.")
                : error.localizedDescription
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .failed,
                    outputJSON: nil,
                    errorCode: "read_skill_failed",
                    errorText: message,
                    resultSummary: nil
                )
            }
            return message
        }
    }
}
#endif
