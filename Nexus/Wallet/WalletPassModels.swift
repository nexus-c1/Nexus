import Foundation
import SwiftData

enum AppleWalletToolAccessMode: String, CaseIterable, Sendable {
    case readOnly
    case readWrite

    nonisolated var allowsWrites: Bool {
        self == .readWrite
    }
}

enum WalletPassTemplateKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case generic
    case eventTicket
    case coupon
    case storeCard

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .generic:
            AppLocalization.string("Generic Pass", default: "Generic Pass")
        case .eventTicket:
            AppLocalization.string("Event Ticket", default: "Event Ticket")
        case .coupon:
            AppLocalization.string("Coupon", default: "Coupon")
        case .storeCard:
            AppLocalization.string("Store Card", default: "Store Card")
        }
    }

    var toolDescription: String {
        switch self {
        case .generic:
            AppLocalization.string("Flexible layout for IDs, memberships, and simple utility passes.", default: "Flexible layout for IDs, memberships, and simple utility passes.")
        case .eventTicket:
            AppLocalization.string("Ticket-style layout for events, check-ins, and reservations.", default: "Ticket-style layout for events, check-ins, and reservations.")
        case .coupon:
            AppLocalization.string("Promotional layout for offers, discounts, and redeemable codes.", default: "Promotional layout for offers, discounts, and redeemable codes.")
        case .storeCard:
            AppLocalization.string("Loyalty-style layout for memberships, stored value, and customer cards.", default: "Loyalty-style layout for memberships, stored value, and customer cards.")
        }
    }

    var defaultBackgroundColorHex: String {
        switch self {
        case .generic:
            "#0B5FFF"
        case .eventTicket:
            "#7A1CAC"
        case .coupon:
            "#C2410C"
        case .storeCard:
            "#047857"
        }
    }
}

enum WalletBarcodeFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case qr = "PKBarcodeFormatQR"
    case pdf417 = "PKBarcodeFormatPDF417"
    case aztec = "PKBarcodeFormatAztec"
    case code128 = "PKBarcodeFormatCode128"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .qr:
            "QR"
        case .pdf417:
            "PDF417"
        case .aztec:
            "Aztec"
        case .code128:
            "Code 128"
        }
    }
}

enum WalletPassRecordStatus: String, CaseIterable, Codable, Sendable {
    case ready
    case exportMissing
    case failed
}

struct WalletPassDraft: Codable, Sendable {
    var templateKindRawValue: String
    var title: String
    var subtitle: String
    var content: String
    var auxiliaryText: String
    var backContent: String
    var qrCodeMessage: String
    var barcodeFormatRawValue: String
    var backgroundColorHex: String
    var foregroundColorHex: String
    var labelColorHex: String
    var expirationDate: String?
    var relevantDate: String?
    var sharingProhibited: Bool

    init(
        templateKind: WalletPassTemplateKind,
        title: String = "",
        subtitle: String = "",
        content: String = "",
        auxiliaryText: String = "",
        backContent: String = "",
        qrCodeMessage: String = "",
        barcodeFormat: WalletBarcodeFormat = .qr,
        backgroundColorHex: String? = nil,
        foregroundColorHex: String = "#FFFFFF",
        labelColorHex: String = "#E5E7EB",
        expirationDate: String? = nil,
        relevantDate: String? = nil,
        sharingProhibited: Bool = false
    ) {
        self.templateKindRawValue = templateKind.rawValue
        self.title = title
        self.subtitle = subtitle
        self.content = content
        self.auxiliaryText = auxiliaryText
        self.backContent = backContent
        self.qrCodeMessage = qrCodeMessage
        self.barcodeFormatRawValue = barcodeFormat.rawValue
        self.backgroundColorHex = backgroundColorHex ?? templateKind.defaultBackgroundColorHex
        self.foregroundColorHex = foregroundColorHex
        self.labelColorHex = labelColorHex
        self.expirationDate = expirationDate
        self.relevantDate = relevantDate
        self.sharingProhibited = sharingProhibited
    }

    var templateKind: WalletPassTemplateKind {
        WalletPassTemplateKind(rawValue: templateKindRawValue) ?? .generic
    }

    var barcodeFormat: WalletBarcodeFormat {
        WalletBarcodeFormat(rawValue: barcodeFormatRawValue) ?? .qr
    }
}

@Model
final class WalletPassRecord {
    var id: UUID = UUID()
    var title: String = ""
    var templateKindRawValue: String = WalletPassTemplateKind.generic.rawValue
    var serialNumber: String = UUID().uuidString.lowercased()
    var passDescription: String = ""
    var organizationName: String = ""
    var passTypeIdentifier: String = ""
    var teamIdentifier: String = ""
    var barcodeMessage: String = ""
    var barcodeFormatRawValue: String = WalletBarcodeFormat.qr.rawValue
    var payloadJSON: String = ""
    var exportedFileRelativePath: String?
    var statusRawValue: String = WalletPassRecordStatus.ready.rawValue
    var lastErrorMessage: String?
    var createdAt: Date = Date.now
    var updatedAt: Date = Date.now

    init(
        id: UUID = UUID(),
        title: String,
        templateKind: WalletPassTemplateKind,
        serialNumber: String = UUID().uuidString.lowercased(),
        passDescription: String,
        organizationName: String,
        passTypeIdentifier: String,
        teamIdentifier: String,
        barcodeMessage: String,
        barcodeFormat: WalletBarcodeFormat,
        payloadJSON: String,
        exportedFileRelativePath: String? = nil,
        status: WalletPassRecordStatus = .ready,
        lastErrorMessage: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.templateKindRawValue = templateKind.rawValue
        self.serialNumber = serialNumber
        self.passDescription = passDescription
        self.organizationName = organizationName
        self.passTypeIdentifier = passTypeIdentifier
        self.teamIdentifier = teamIdentifier
        self.barcodeMessage = barcodeMessage
        self.barcodeFormatRawValue = barcodeFormat.rawValue
        self.payloadJSON = payloadJSON
        self.exportedFileRelativePath = exportedFileRelativePath
        self.statusRawValue = status.rawValue
        self.lastErrorMessage = lastErrorMessage
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var templateKind: WalletPassTemplateKind {
        WalletPassTemplateKind(rawValue: templateKindRawValue) ?? .generic
    }

    var barcodeFormat: WalletBarcodeFormat {
        WalletBarcodeFormat(rawValue: barcodeFormatRawValue) ?? .qr
    }

    var status: WalletPassRecordStatus {
        get { WalletPassRecordStatus(rawValue: statusRawValue) ?? .ready }
        set { statusRawValue = newValue.rawValue }
    }
}
