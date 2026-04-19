import Foundation
import SwiftData

@Model
final class Branch {
    var id: UUID = UUID()
    var conversationID: UUID = UUID()
    var rootTurnID: UUID?
    var headTurnID: UUID?
    var parentBranchID: UUID?
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now
    var typeRawValue: String = BranchType.normal.rawValue
    var isPrimary: Bool = false
    var displayName: String = ""

    init(
        id: UUID = UUID(),
        conversationID: UUID,
        rootTurnID: UUID? = nil,
        headTurnID: UUID? = nil,
        parentBranchID: UUID? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        type: BranchType = .normal,
        isPrimary: Bool = false,
        displayName: String
    ) {
        self.id = id
        self.conversationID = conversationID
        self.rootTurnID = rootTurnID
        self.headTurnID = headTurnID
        self.parentBranchID = parentBranchID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        typeRawValue = type.rawValue
        self.isPrimary = isPrimary
        self.displayName = displayName
    }

    var type: BranchType {
        get { BranchType(rawValue: typeRawValue) ?? .normal }
        set { typeRawValue = newValue.rawValue }
    }
}
