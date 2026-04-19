import Foundation
import SwiftData

@Model
final class DevicePeerState {
    var id: UUID = UUID()
    var deviceID: String = ""
    var platform: String = ""
    var lastSeenAt: Date = Date.now
    var appVersion: String = ""
    var buildNumber: String = ""
    var capabilityTier: String = ""

    init(
        id: UUID = UUID(),
        deviceID: String,
        platform: String,
        lastSeenAt: Date = .now,
        appVersion: String,
        buildNumber: String,
        capabilityTier: String
    ) {
        self.id = id
        self.deviceID = deviceID
        self.platform = platform
        self.lastSeenAt = lastSeenAt
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.capabilityTier = capabilityTier
    }
}
