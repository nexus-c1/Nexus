import Foundation
import SwiftData

@Model
final class ToolResult {
    var id: UUID = UUID()
    var toolCallID: UUID = UUID()
    var outputJSON: Data?
    var errorCode: String?
    var errorText: String?
    var resultSummary: String?

    init(
        id: UUID = UUID(),
        toolCallID: UUID,
        outputJSON: Data? = nil,
        errorCode: String? = nil,
        errorText: String? = nil,
        resultSummary: String? = nil
    ) {
        self.id = id
        self.toolCallID = toolCallID
        self.outputJSON = outputJSON
        self.errorCode = errorCode
        self.errorText = errorText
        self.resultSummary = resultSummary
    }
}
