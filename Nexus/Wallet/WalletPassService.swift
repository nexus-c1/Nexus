import CryptoKit
import Foundation
import Security
import SwiftData
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif


enum AppleWalletToolError: LocalizedError {
    case writeNotAllowed
    case invalidAction
    case unsupportedTemplate(String)
    case missingPassID
    case passNotFound(String)
    case missingTitle
    case missingContent
    case missingQRCode
    case templateNotAllowed(String)
    case signerNotConfigured
    case missingPassTypeIdentifier
    case missingTeamIdentifier
    case missingOrganizationName
    case invalidDate(String)
    case invalidColor(String)
    case invalidCertificate
    case invalidWWDRCertificate
    case exportUnavailable
    case unavailableOnCurrentPlatform

    var errorDescription: String? {
        switch self {
        case .writeNotAllowed:
            return AppLocalization.string("This Apple Wallet tool is currently configured for read-only access.", default: "This Apple Wallet tool is currently configured for read-only access.")
        case .invalidAction:
            return AppLocalization.string("The Apple Wallet action must be list_templates, list_passes, create_pass, update_pass, export_pass, or delete_pass.", default: "The Apple Wallet action must be list_templates, list_passes, create_pass, update_pass, export_pass, or delete_pass.")
        case .unsupportedTemplate(let rawValue):
            return AppLocalization.format("The Apple Wallet template is unsupported: %@", default: "The Apple Wallet template is unsupported: %@", rawValue)
        case .missingPassID:
            return AppLocalization.string("A pass identifier is required for this Apple Wallet action.", default: "A pass identifier is required for this Apple Wallet action.")
        case .passNotFound(let rawValue):
            return AppLocalization.format("The requested Apple Wallet pass could not be found: %@", default: "The requested Apple Wallet pass could not be found: %@", rawValue)
        case .missingTitle:
            return AppLocalization.string("A pass title is required.", default: "A pass title is required.")
        case .missingContent:
            return AppLocalization.string("Pass content is required.", default: "Pass content is required.")
        case .missingQRCode:
            return AppLocalization.string("QR code content is required.", default: "QR code content is required.")
        case .templateNotAllowed(let rawValue):
            return AppLocalization.format("That Apple Wallet template is blocked by tool settings: %@", default: "That Apple Wallet template is blocked by tool settings: %@", rawValue)
        case .signerNotConfigured:
            return AppLocalization.string("Wallet signing is not configured yet. Import a pass certificate and WWDR certificate in Wallet settings.", default: "Wallet signing is not configured yet. Import a pass certificate and WWDR certificate in Wallet settings.")
        case .missingPassTypeIdentifier:
            return AppLocalization.string("A Wallet pass type identifier is required in settings.", default: "A Wallet pass type identifier is required in settings.")
        case .missingTeamIdentifier:
            return AppLocalization.string("A Wallet team identifier is required in settings.", default: "A Wallet team identifier is required in settings.")
        case .missingOrganizationName:
            return AppLocalization.string("A Wallet organization name is required in settings.", default: "A Wallet organization name is required in settings.")
        case .invalidDate(let rawValue):
            return AppLocalization.format("The date is invalid: %@", default: "The date is invalid: %@", rawValue)
        case .invalidColor(let rawValue):
            return AppLocalization.format("The color value is invalid: %@", default: "The color value is invalid: %@", rawValue)
        case .invalidCertificate:
            return AppLocalization.string("The imported pass certificate is invalid or the password is incorrect.", default: "The imported pass certificate is invalid or the password is incorrect.")
        case .invalidWWDRCertificate:
            return AppLocalization.string("The imported WWDR certificate is invalid.", default: "The imported WWDR certificate is invalid.")
        case .exportUnavailable:
            return AppLocalization.string("The Wallet pass file is unavailable.", default: "The Wallet pass file is unavailable.")
        case .unavailableOnCurrentPlatform:
            return AppLocalization.string("Apple Wallet pass signing is unavailable on this platform.", default: "Apple Wallet pass signing is unavailable on this platform.")
        }
    }
}

struct AppleWalletToolRequest: Sendable {
    let action: String
    let passID: String?
    let templateID: String?
    let title: String?
    let subtitle: String?
    let content: String?
    let auxiliaryText: String?
    let backContent: String?
    let qrCodeMessage: String?
    let barcodeFormat: String?
    let backgroundColorHex: String?
    let foregroundColorHex: String?
    let labelColorHex: String?
    let expirationDate: String?
    let relevantDate: String?
    let sharingProhibited: Bool?
}

struct AppleWalletToolExecutionResult: Sendable {
    let outputText: String
    let outputJSON: Data
    let resultSummary: String
}

struct WalletSignerConfiguration: Sendable {
    let passTypeIdentifier: String
    let teamIdentifier: String
    let organizationName: String
    let signerP12Data: Data
    let signerPassword: String
    let wwdrCertificateData: Data
}

enum WalletPassManagedDefaults {
    static let fallbackOrganizationName = "Nexus"
    static let fallbackPassTypeIdentifier = "pass.com.nexus.default"
    static let signerInfoKey = "NexusWalletPassCertificateName"
    static let signerPasswordInfoKey = "NexusWalletPassCertificatePassword"
    static let wwdrInfoKey = "NexusWalletWWDRCertificateName"
    static let passTypeInfoKey = "NexusWalletPassTypeIdentifier"
    static let teamInfoKey = "NexusWalletTeamIdentifier"
    static let organizationInfoKey = "NexusWalletOrganizationName"

    static let defaultSignerResourceNames = [
        "NexusPassCertificate",
        "WalletPassCertificate",
        "AppleWalletPassCertificate"
    ]

    static let defaultWWDRResourceNames = [
        "AppleWWDRCAG4",
        "AppleWWDRCA",
        "WalletWWDR",
        "AppleWWDR"
    ]

    static func resolvedPassTypeIdentifier(from settings: ModelServiceSettings) -> String {
        let explicitValue = (settings.walletPassTypeIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if explicitValue.isEmpty == false {
            return explicitValue
        }

        if let infoValue = (Bundle.main.object(forInfoDictionaryKey: passTypeInfoKey) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           infoValue.isEmpty == false {
            return infoValue
        }

        if let bundleIdentifier = Bundle.main.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
           bundleIdentifier.isEmpty == false {
            return "pass.\(bundleIdentifier)"
        }

        return fallbackPassTypeIdentifier
    }

    static func resolvedTeamIdentifier(from settings: ModelServiceSettings) -> String {
        let explicitValue = (settings.walletTeamIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if explicitValue.isEmpty == false {
            return explicitValue
        }

        if let infoValue = (Bundle.main.object(forInfoDictionaryKey: teamInfoKey) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           infoValue.isEmpty == false {
            return infoValue
        }

        return ""
    }

    static func resolvedOrganizationName(from settings: ModelServiceSettings) -> String {
        let explicitValue = (settings.walletOrganizationName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if explicitValue.isEmpty == false {
            return explicitValue
        }

        if let infoValue = (Bundle.main.object(forInfoDictionaryKey: organizationInfoKey) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           infoValue.isEmpty == false {
            return infoValue
        }

        return (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
            ?? fallbackOrganizationName
    }

    static func bundleSignerData() -> Data? {
        resourceData(
            configuredName: Bundle.main.object(forInfoDictionaryKey: signerInfoKey) as? String,
            defaultNames: defaultSignerResourceNames,
            extensions: ["p12", "pkcs12"]
        )
    }

    static func bundleSignerPassword() -> String? {
        (Bundle.main.object(forInfoDictionaryKey: signerPasswordInfoKey) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
    }

    static func bundleWWDRData() -> Data? {
        resourceData(
            configuredName: Bundle.main.object(forInfoDictionaryKey: wwdrInfoKey) as? String,
            defaultNames: defaultWWDRResourceNames,
            extensions: ["cer", "crt", "pem", "der"]
        )
    }

    private static func resourceData(
        configuredName: String?,
        defaultNames: [String],
        extensions: [String]
    ) -> Data? {
        let candidateNames = [configuredName?.trimmingCharacters(in: .whitespacesAndNewlines)]
            .compactMap { $0?.nilIfEmpty } + defaultNames

        for name in candidateNames {
            let baseName = (name as NSString).deletingPathExtension
            let explicitExtension = (name as NSString).pathExtension.nilIfEmpty

            if let explicitExtension,
               let url = Bundle.main.url(forResource: baseName, withExtension: explicitExtension),
               let data = try? Data(contentsOf: url) {
                return data
            }

            for fileExtension in extensions {
                if let url = Bundle.main.url(forResource: baseName, withExtension: fileExtension),
                   let data = try? Data(contentsOf: url) {
                    return data
                }
            }
        }

        return nil
    }
}

enum WalletCredentialKind: String {
    case signerP12
    case signerPassword
    case wwdrCertificate
}

enum WalletCredentialStore {
    private static let service = (Bundle.main.bundleIdentifier ?? "com.nexus.Nexus") + ".wallet"

    static func save(data: Data, kind: WalletCredentialKind) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: kind.rawValue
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

    static func load(kind: WalletCredentialKind) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: kind.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else {
            return nil
        }
        return result as? Data
    }

    static func delete(kind: WalletCredentialKind) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: kind.rawValue
        ]
        SecItemDelete(query as CFDictionary)
    }
}

enum WalletPassFileStore {
    static let directoryName = "WalletPasses"

    static func baseDirectoryURL() throws -> URL {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appendingPathComponent(directoryName, isDirectory: true)

        if FileManager.default.fileExists(atPath: base.path) == false {
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        }
        return base
    }

    static func fileURL(for recordID: UUID) throws -> URL {
        try baseDirectoryURL().appendingPathComponent(recordID.uuidString.lowercased()).appendingPathExtension("pkpass")
    }
}

@MainActor
enum WalletPassSettingsResolver {
    static func signerConfiguration(from settings: ModelServiceSettings) throws -> WalletSignerConfiguration {
        let passTypeIdentifier = WalletPassManagedDefaults.resolvedPassTypeIdentifier(from: settings)
        guard passTypeIdentifier.isEmpty == false else {
            throw AppleWalletToolError.missingPassTypeIdentifier
        }

        let teamIdentifier = WalletPassManagedDefaults.resolvedTeamIdentifier(from: settings)
        guard teamIdentifier.isEmpty == false else {
            throw AppleWalletToolError.missingTeamIdentifier
        }

        let organizationName = WalletPassManagedDefaults.resolvedOrganizationName(from: settings)
        guard organizationName.isEmpty == false else {
            throw AppleWalletToolError.missingOrganizationName
        }

        if let managedSigner = managedBundleSignerConfiguration(
            passTypeIdentifier: passTypeIdentifier,
            teamIdentifier: teamIdentifier,
            organizationName: organizationName
        ) {
            return managedSigner
        }

        guard
            let signerP12Data = WalletCredentialStore.load(kind: .signerP12),
            let signerPasswordData = WalletCredentialStore.load(kind: .signerPassword),
            let signerPassword = String(data: signerPasswordData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
            let wwdrCertificateData = WalletCredentialStore.load(kind: .wwdrCertificate)
        else {
            throw AppleWalletToolError.signerNotConfigured
        }

        return WalletSignerConfiguration(
            passTypeIdentifier: passTypeIdentifier,
            teamIdentifier: teamIdentifier,
            organizationName: organizationName,
            signerP12Data: signerP12Data,
            signerPassword: signerPassword,
            wwdrCertificateData: wwdrCertificateData
        )
    }

    static func applyManagedDefaultsIfNeeded(to settings: ModelServiceSettings, modelContext: ModelContext) {
        var didChange = false

        let passTypeIdentifier = WalletPassManagedDefaults.resolvedPassTypeIdentifier(from: settings)
        if (settings.walletPassTypeIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           passTypeIdentifier.isEmpty == false {
            settings.walletPassTypeIdentifier = passTypeIdentifier
            didChange = true
        }

        let organizationName = WalletPassManagedDefaults.resolvedOrganizationName(from: settings)
        if (settings.walletOrganizationName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           organizationName.isEmpty == false {
            settings.walletOrganizationName = organizationName
            didChange = true
        }

        let teamIdentifier = WalletPassManagedDefaults.resolvedTeamIdentifier(from: settings)
        if (settings.walletTeamIdentifier ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           teamIdentifier.isEmpty == false {
            settings.walletTeamIdentifier = teamIdentifier
            didChange = true
        }

        if didChange {
            settings.updatedAt = .now
            try? modelContext.save()
        }
    }

    static func hasSignerMaterialsAvailable(settings: ModelServiceSettings) -> Bool {
        managedBundleSignerConfiguration(
            passTypeIdentifier: WalletPassManagedDefaults.resolvedPassTypeIdentifier(from: settings),
            teamIdentifier: WalletPassManagedDefaults.resolvedTeamIdentifier(from: settings),
            organizationName: WalletPassManagedDefaults.resolvedOrganizationName(from: settings)
        ) != nil || (
            WalletCredentialStore.load(kind: .signerP12) != nil &&
            WalletCredentialStore.load(kind: .signerPassword) != nil &&
            WalletCredentialStore.load(kind: .wwdrCertificate) != nil
        )
    }

    private static func managedBundleSignerConfiguration(
        passTypeIdentifier: String,
        teamIdentifier: String,
        organizationName: String
    ) -> WalletSignerConfiguration? {
        guard
            let signerP12Data = WalletPassManagedDefaults.bundleSignerData(),
            let signerPassword = WalletPassManagedDefaults.bundleSignerPassword(),
            let wwdrCertificateData = WalletPassManagedDefaults.bundleWWDRData()
        else {
            return nil
        }

        return WalletSignerConfiguration(
            passTypeIdentifier: passTypeIdentifier,
            teamIdentifier: teamIdentifier,
            organizationName: organizationName,
            signerP12Data: signerP12Data,
            signerPassword: signerPassword,
            wwdrCertificateData: wwdrCertificateData
        )
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
