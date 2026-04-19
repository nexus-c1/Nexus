import Foundation
import SwiftData

@Model
final class ActivitySnapshot {
    var id: UUID = UUID()
    var conversationID: UUID = UUID()
    var branchID: UUID = UUID()
    var turnID: UUID?
    var scrollAnchor: String?
    var activeGenerationRunID: UUID?
    var createdAt: Date = Date.now

    init(
        id: UUID = UUID(),
        conversationID: UUID,
        branchID: UUID,
        turnID: UUID? = nil,
        scrollAnchor: String? = nil,
        activeGenerationRunID: UUID? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.conversationID = conversationID
        self.branchID = branchID
        self.turnID = turnID
        self.scrollAnchor = scrollAnchor
        self.activeGenerationRunID = activeGenerationRunID
        self.createdAt = createdAt
    }
}
