import Foundation
import SwiftData

@Model
final class ToolCall {
    var id: UUID = UUID()
    var generationRunID: UUID = UUID()
    var toolName: String = ""
    var invokedAt: Date = Date.now
    var completedAt: Date?
    var inputJSON: Data = Data()
    var statusRawValue: String = ToolCallStatus.running.rawValue

    init(
        id: UUID = UUID(),
        generationRunID: UUID,
        toolName: String,
        invokedAt: Date = .now,
        completedAt: Date? = nil,
        inputJSON: Data,
        status: ToolCallStatus = .running
    ) {
        self.id = id
        self.generationRunID = generationRunID
        self.toolName = toolName
        self.invokedAt = invokedAt
        self.completedAt = completedAt
        self.inputJSON = inputJSON
        statusRawValue = status.rawValue
    }

    var status: ToolCallStatus {
        get { ToolCallStatus(rawValue: statusRawValue) ?? .running }
        set { statusRawValue = newValue.rawValue }
    }
}
