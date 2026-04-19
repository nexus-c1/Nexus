import Foundation
import SwiftData

@Model
final class Conversation {
    var id: UUID = UUID()
    var projectID: UUID?
    var title: String = ""
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var primaryBranchID: UUID?
    var lastSummaryID: UUID?
    var archived: Bool = false
    var pinned: Bool = false
    var schemaVersion: Int = 1
    var autoRenameTurnCount: Int?
    var toolAccessModeRawValue: String?
    var toolCallLimit: Int?

    init(
        id: UUID = UUID(),
        projectID: UUID? = nil,
        title: String,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        primaryBranchID: UUID? = nil,
        lastSummaryID: UUID? = nil,
        archived: Bool = false,
        pinned: Bool = false,
        schemaVersion: Int = 1,
        autoRenameTurnCount: Int? = nil,
        toolAccessMode: ConversationToolAccessMode? = nil,
        toolCallLimit: Int? = nil
    ) {
        self.id = id
        self.projectID = projectID
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.primaryBranchID = primaryBranchID
        self.lastSummaryID = lastSummaryID
        self.archived = archived
        self.pinned = pinned
        self.schemaVersion = schemaVersion
        self.autoRenameTurnCount = autoRenameTurnCount
        toolAccessModeRawValue = toolAccessMode?.rawValue
        self.toolCallLimit = toolCallLimit
    }

    var toolAccessMode: ConversationToolAccessMode? {
        get { toolAccessModeRawValue.flatMap(ConversationToolAccessMode.init(rawValue:)) }
        set { toolAccessModeRawValue = newValue?.rawValue }
    }
}
