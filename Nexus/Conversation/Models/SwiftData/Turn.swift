import Foundation
import SwiftData

@Model
final class Turn {
    var id: UUID = UUID()
    var conversationID: UUID = UUID()
    var branchID: UUID = UUID()
    var parentTurnID: UUID?
    var roleRawValue: String = TurnRole.user.rawValue
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var deviceID: String = ""
    var statusRawValue: String = TurnStatus.complete.rawValue
    var contentPreview: String = ""
    var generationRunID: UUID?
    var summaryCheckpointID: UUID?

    init(
        id: UUID = UUID(),
        conversationID: UUID,
        branchID: UUID,
        parentTurnID: UUID? = nil,
        role: TurnRole,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        deviceID: String,
        status: TurnStatus = .complete,
        contentPreview: String,
        generationRunID: UUID? = nil,
        summaryCheckpointID: UUID? = nil
    ) {
        self.id = id
        self.conversationID = conversationID
        self.branchID = branchID
        self.parentTurnID = parentTurnID
        roleRawValue = role.rawValue
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deviceID = deviceID
        statusRawValue = status.rawValue
        self.contentPreview = contentPreview
        self.generationRunID = generationRunID
        self.summaryCheckpointID = summaryCheckpointID
    }

    var role: TurnRole {
        get { TurnRole(rawValue: roleRawValue) ?? .user }
        set { roleRawValue = newValue.rawValue }
    }

    var status: TurnStatus {
        get { TurnStatus(rawValue: statusRawValue) ?? .complete }
        set { statusRawValue = newValue.rawValue }
    }
}
