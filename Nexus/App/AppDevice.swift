import Foundation
import Security
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

enum AppDevice {
    private static let serviceName = Bundle.main.bundleIdentifier ?? "com.nexus.app"
    private static let accountName = "nexus-device-id"

    static let currentID: String = loadOrCreateDeviceID()

    static var peerDisplayName: String {
        let baseName = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        return baseName.isEmpty ? platformName : baseName
    }

    static var platformName: String {
#if os(macOS)
        "macOS"
#elseif os(iOS)
        "iOS"
#else
        "Apple"
#endif
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    static var capabilityTier: String {
        "cloudkit+p2p"
    }

    private static var deviceName: String {
#if os(macOS)
        Host.current().localizedName ?? "Mac"
#elseif os(iOS)
        UIDevice.current.name
#else
        platformName
#endif
    }

    private static func loadOrCreateDeviceID() -> String {
        if let existing = loadDeviceID() {
            return existing
        }

        let newID = UUID().uuidString.lowercased()
        saveDeviceID(newID)
        return newID
    }

    private static func loadDeviceID() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let string = String(data: data, encoding: .utf8),
              string.isEmpty == false else {
            return nil
        }
        return string
    }

    private static func saveDeviceID(_ deviceID: String) {
        let data = Data(deviceID.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var insertQuery = query
            insertQuery[kSecValueData as String] = data
            SecItemAdd(insertQuery as CFDictionary, nil)
        }
    }
}
