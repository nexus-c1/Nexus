import Foundation
import SwiftData

@Model
final class SummaryCheckpoint {
    var id: UUID = UUID()
    var conversationID: UUID = UUID()
    var branchID: UUID = UUID()
    var anchorTurnID: UUID = UUID()
    var createdAt: Date = Date.now
    var summaryText: String = ""
    var tokenEstimate: Int = 0
    var modelIdentifier: String = ""

    init(
        id: UUID = UUID(),
        conversationID: UUID,
        branchID: UUID,
        anchorTurnID: UUID,
        createdAt: Date = .now,
        summaryText: String,
        tokenEstimate: Int,
        modelIdentifier: String
    ) {
        self.id = id
        self.conversationID = conversationID
        self.branchID = branchID
        self.anchorTurnID = anchorTurnID
        self.createdAt = createdAt
        self.summaryText = summaryText
        self.tokenEstimate = tokenEstimate
        self.modelIdentifier = modelIdentifier
    }
}
