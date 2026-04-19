import Foundation
import SwiftData

@Model
final class MergeRecord {
    var id: UUID = UUID()
    var conversationID: UUID = UUID()
    var sourceBranchAID: UUID = UUID()
    var sourceBranchBID: UUID = UUID()
    var sourceHeadTurnAID: UUID?
    var sourceHeadTurnBID: UUID?
    var createdAt: Date = Date.now
    var strategyRawValue: String = MergeStrategy.syntheticContinuation.rawValue
    var statusRawValue: String = MergeRecordStatus.completed.rawValue
    var mergedBranchID: UUID?
    var mergedTurnID: UUID?
    var explanation: String?

    init(
        id: UUID = UUID(),
        conversationID: UUID,
        sourceBranchAID: UUID,
        sourceBranchBID: UUID,
        sourceHeadTurnAID: UUID? = nil,
        sourceHeadTurnBID: UUID? = nil,
        createdAt: Date = .now,
        strategy: MergeStrategy = .syntheticContinuation,
        status: MergeRecordStatus = .completed,
        mergedBranchID: UUID? = nil,
        mergedTurnID: UUID? = nil,
        explanation: String? = nil
    ) {
        self.id = id
        self.conversationID = conversationID
        self.sourceBranchAID = sourceBranchAID
        self.sourceBranchBID = sourceBranchBID
        self.sourceHeadTurnAID = sourceHeadTurnAID
        self.sourceHeadTurnBID = sourceHeadTurnBID
        self.createdAt = createdAt
        strategyRawValue = strategy.rawValue
        statusRawValue = status.rawValue
        self.mergedBranchID = mergedBranchID
        self.mergedTurnID = mergedTurnID
        self.explanation = explanation
    }

    var strategy: MergeStrategy {
        get { MergeStrategy(rawValue: strategyRawValue) ?? .syntheticContinuation }
        set { strategyRawValue = newValue.rawValue }
    }

    var status: MergeRecordStatus {
        get { MergeRecordStatus(rawValue: statusRawValue) ?? .completed }
        set { statusRawValue = newValue.rawValue }
    }
}
