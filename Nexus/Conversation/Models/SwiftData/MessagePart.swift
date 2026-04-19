import Foundation
import SwiftData

@Model
final class MessagePart {
    var id: UUID = UUID()
    var turnID: UUID = UUID()
    var ordinal: Int = 0
    var partTypeRawValue: String = MessagePartType.text.rawValue
    var text: String?
    var blobRef: String?
    var metadataJSON: Data?

    init(
        id: UUID = UUID(),
        turnID: UUID,
        ordinal: Int,
        partType: MessagePartType = .text,
        text: String? = nil,
        blobRef: String? = nil,
        metadataJSON: Data? = nil
    ) {
        self.id = id
        self.turnID = turnID
        self.ordinal = ordinal
        partTypeRawValue = partType.rawValue
        self.text = text
        self.blobRef = blobRef
        self.metadataJSON = metadataJSON
    }

    var partType: MessagePartType {
        get { MessagePartType(rawValue: partTypeRawValue) ?? .text }
        set { partTypeRawValue = newValue.rawValue }
    }
}
