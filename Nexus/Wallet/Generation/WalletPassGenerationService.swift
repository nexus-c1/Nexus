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

#if os(macOS)
private typealias WalletCMSEncoder = CFTypeRef

@_silgen_name("CMSEncoderCreate")
private func WalletCMSEncoderCreate(_ cmsEncoderOut: UnsafeMutablePointer<WalletCMSEncoder?>) -> OSStatus

@_silgen_name("CMSEncoderAddSigners")
private func WalletCMSEncoderAddSigners(_ cmsEncoder: WalletCMSEncoder, _ signerOrArray: CFTypeRef) -> OSStatus

@_silgen_name("CMSEncoderAddSupportingCerts")
private func WalletCMSEncoderAddSupportingCerts(_ cmsEncoder: WalletCMSEncoder, _ certOrArray: CFTypeRef) -> OSStatus

@_silgen_name("CMSEncoderSetHasDetachedContent")
private func WalletCMSEncoderSetHasDetachedContent(_ cmsEncoder: WalletCMSEncoder, _ detachedContent: Bool) -> OSStatus

@_silgen_name("CMSEncoderUpdateContent")
private func WalletCMSEncoderUpdateContent(_ cmsEncoder: WalletCMSEncoder, _ content: UnsafeRawPointer, _ contentLen: Int) -> OSStatus

@_silgen_name("CMSEncoderCopyEncodedContent")
private func WalletCMSEncoderCopyEncodedContent(_ cmsEncoder: WalletCMSEncoder, _ encodedContentOut: UnsafeMutablePointer<CFData?>) -> OSStatus
#endif

struct WalletPassGenerationService {
    let modelContext: ModelContext

    func availableTemplates(configuration: AgentToolConfiguration) -> [WalletPassTemplateKind] {
        WalletPassTemplateKind.allCases.filter { configuration.isWalletTemplateAllowed($0.rawValue) }
    }

    @MainActor
    func listPasses() throws -> [WalletPassRecord] {
        let descriptor = FetchDescriptor<WalletPassRecord>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        return try modelContext.fetch(descriptor)
    }

    @MainActor
    func execute(
        request: AppleWalletToolRequest,
        configuration: AgentToolConfiguration
    ) throws -> AppleWalletToolExecutionResult {
        let action = request.action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch action {
        case "list_templates":
            return try listTemplates(configuration: configuration)
        case "list_passes":
            return try listStoredPasses()
        case "create_pass":
            guard configuration.walletAccessMode.allowsWrites else {
                throw AppleWalletToolError.writeNotAllowed
            }
            return try createPass(request: request, configuration: configuration)
        case "update_pass":
            guard configuration.walletAccessMode.allowsWrites else {
                throw AppleWalletToolError.writeNotAllowed
            }
            return try updatePass(request: request, configuration: configuration)
        case "delete_pass":
            guard configuration.walletAccessMode.allowsWrites else {
                throw AppleWalletToolError.writeNotAllowed
            }
            return try deletePass(request: request)
        case "export_pass":
            return try exportPass(request: request)
        default:
            throw AppleWalletToolError.invalidAction
        }
    }

    @MainActor
    private func listTemplates(configuration: AgentToolConfiguration) throws -> AppleWalletToolExecutionResult {
        let templates = availableTemplates(configuration: configuration).map {
            [
                "id": $0.rawValue,
                "title": $0.displayName,
                "detail": $0.toolDescription
            ]
        }
        let summary = AppLocalization.format(
            "Found %lld Apple Wallet template(s).",
            default: "Found %lld Apple Wallet template(s).",
            templates.count
        )
        let outputText = ([summary] + templates.map {
            "- id: \($0["id"] ?? "") | title: \($0["title"] ?? "") | detail: \($0["detail"] ?? "")"
        }).joined(separator: "\n")
        let outputJSON = try jsonData([
            "action": "list_templates",
            "templates": templates,
            "count": templates.count,
            "value": outputText
        ])
        return .init(outputText: outputText, outputJSON: outputJSON, resultSummary: summary)
    }

    @MainActor
    private func listStoredPasses() throws -> AppleWalletToolExecutionResult {
        let records = try reconcileStoredPassStatuses(records: listPasses())
        let passes = records.map(passDictionary)
        let summary = AppLocalization.format(
            "Found %lld Apple Wallet pass(es).",
            default: "Found %lld Apple Wallet pass(es).",
            passes.count
        )
        let lines = passes.map {
            "- id: \($0["id"] ?? "") | title: \($0["title"] ?? "") | template: \($0["templateID"] ?? "") | status: \($0["status"] ?? "")"
        }
        let outputText = ([summary] + lines).joined(separator: "\n")
        let outputJSON = try jsonData([
            "action": "list_passes",
            "passes": passes,
            "count": passes.count,
            "value": outputText
        ])
        return .init(outputText: outputText, outputJSON: outputJSON, resultSummary: summary)
    }

    @MainActor
    private func createPass(
        request: AppleWalletToolRequest,
        configuration: AgentToolConfiguration
    ) throws -> AppleWalletToolExecutionResult {
        let template = try resolvedTemplate(from: request.templateID)
        guard configuration.isWalletTemplateAllowed(template.rawValue) else {
            throw AppleWalletToolError.templateNotAllowed(template.displayName)
        }

        let draft = try resolvedDraft(from: request, template: template, existing: nil)
        let signer = try currentSignerConfiguration()
        let recordID = UUID()
        let serialNumber = UUID().uuidString.lowercased()
        let payloadJSON = try encodedDraftString(draft)
        let outputURL = try WalletPassFileStore.fileURL(for: recordID)
        try generatePassFile(
            recordID: recordID,
            serialNumber: serialNumber,
            draft: draft,
            signer: signer,
            outputURL: outputURL
        )

        let record = WalletPassRecord(
            id: recordID,
            title: draft.title,
            templateKind: draft.templateKind,
            serialNumber: serialNumber,
            passDescription: draft.content,
            organizationName: signer.organizationName,
            passTypeIdentifier: signer.passTypeIdentifier,
            teamIdentifier: signer.teamIdentifier,
            barcodeMessage: draft.qrCodeMessage,
            barcodeFormat: draft.barcodeFormat,
            payloadJSON: payloadJSON,
            exportedFileRelativePath: outputURL.lastPathComponent,
            status: .ready
        )
        modelContext.insert(record)
        try modelContext.save()

        let outputText = AppLocalization.format(
            "Created Apple Wallet pass %@.\n- id: %@\n- template: %@\n- file: %@",
            default: "Created Apple Wallet pass %@.\n- id: %@\n- template: %@\n- file: %@",
            draft.title,
            record.id.uuidString,
            draft.templateKind.displayName,
            outputURL.path
        )
        let outputJSON = try jsonData([
            "action": "create_pass",
            "pass": passDictionary(record),
            "filePath": outputURL.path,
            "value": outputText
        ])
        let summary = AppLocalization.format(
            "Created Apple Wallet pass %@.",
            default: "Created Apple Wallet pass %@.",
            draft.title
        )
        return .init(outputText: outputText, outputJSON: outputJSON, resultSummary: summary)
    }

    @MainActor
    private func updatePass(
        request: AppleWalletToolRequest,
        configuration: AgentToolConfiguration
    ) throws -> AppleWalletToolExecutionResult {
        let record = try fetchRecord(idString: request.passID)
        let existingDraft = try decodedDraft(from: record)
        let template = try resolvedTemplate(from: request.templateID ?? record.templateKind.rawValue)
        guard configuration.isWalletTemplateAllowed(template.rawValue) else {
            throw AppleWalletToolError.templateNotAllowed(template.displayName)
        }

        let updatedDraft = try resolvedDraft(from: request, template: template, existing: existingDraft)
        let signer = try currentSignerConfiguration()
        let outputURL = try WalletPassFileStore.fileURL(for: record.id)
        try generatePassFile(
            recordID: record.id,
            serialNumber: record.serialNumber,
            draft: updatedDraft,
            signer: signer,
            outputURL: outputURL
        )

        record.title = updatedDraft.title
        record.templateKindRawValue = updatedDraft.templateKind.rawValue
        record.passDescription = updatedDraft.content
        record.organizationName = signer.organizationName
        record.passTypeIdentifier = signer.passTypeIdentifier
        record.teamIdentifier = signer.teamIdentifier
        record.barcodeMessage = updatedDraft.qrCodeMessage
        record.barcodeFormatRawValue = updatedDraft.barcodeFormat.rawValue
        record.payloadJSON = try encodedDraftString(updatedDraft)
        record.exportedFileRelativePath = outputURL.lastPathComponent
        record.status = .ready
        record.lastErrorMessage = nil
        record.updatedAt = .now
        try modelContext.save()

        let outputText = AppLocalization.format(
            "Updated Apple Wallet pass %@.\n- id: %@\n- file: %@",
            default: "Updated Apple Wallet pass %@.\n- id: %@\n- file: %@",
            record.title,
            record.id.uuidString,
            outputURL.path
        )
        let outputJSON = try jsonData([
            "action": "update_pass",
            "pass": passDictionary(record),
            "filePath": outputURL.path,
            "value": outputText
        ])
        let summary = AppLocalization.format(
            "Updated Apple Wallet pass %@.",
            default: "Updated Apple Wallet pass %@.",
            record.title
        )
        return .init(outputText: outputText, outputJSON: outputJSON, resultSummary: summary)
    }

    @MainActor
    private func exportPass(request: AppleWalletToolRequest) throws -> AppleWalletToolExecutionResult {
        let record = try fetchRecord(idString: request.passID)
        let url = try fileURL(for: record)
        guard FileManager.default.fileExists(atPath: url.path) else {
            record.status = .exportMissing
            record.lastErrorMessage = AppleWalletToolError.exportUnavailable.localizedDescription
            record.updatedAt = .now
            try? modelContext.save()
            throw AppleWalletToolError.exportUnavailable
        }
        if record.status != .ready || record.lastErrorMessage != nil {
            record.status = .ready
            record.lastErrorMessage = nil
            record.updatedAt = .now
            try? modelContext.save()
        }
        let outputText = AppLocalization.format(
            "Apple Wallet pass %@ is ready at %@.",
            default: "Apple Wallet pass %@ is ready at %@.",
            record.title,
            url.path
        )
        let outputJSON = try jsonData([
            "action": "export_pass",
            "pass": passDictionary(record),
            "filePath": url.path,
            "value": outputText
        ])
        let summary = AppLocalization.format(
            "Prepared Apple Wallet pass %@ for export.",
            default: "Prepared Apple Wallet pass %@ for export.",
            record.title
        )
        return .init(outputText: outputText, outputJSON: outputJSON, resultSummary: summary)
    }

    @MainActor
    private func deletePass(request: AppleWalletToolRequest) throws -> AppleWalletToolExecutionResult {
        let record = try fetchRecord(idString: request.passID)
        let title = record.title
        let url = try? fileURL(for: record)
        if let url {
            try? FileManager.default.removeItem(at: url)
        }
        modelContext.delete(record)
        try modelContext.save()

        let outputText = AppLocalization.format(
            "Deleted Apple Wallet pass %@.",
            default: "Deleted Apple Wallet pass %@.",
            title
        )
        let outputJSON = try jsonData([
            "action": "delete_pass",
            "deletedPassID": record.id.uuidString,
            "value": outputText
        ])
        return .init(outputText: outputText, outputJSON: outputJSON, resultSummary: outputText)
    }

    @MainActor
    private func fetchRecord(idString: String?) throws -> WalletPassRecord {
        let trimmed = (idString ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false, let uuid = UUID(uuidString: trimmed) else {
            throw AppleWalletToolError.missingPassID
        }
        let descriptor = FetchDescriptor<WalletPassRecord>(
            predicate: #Predicate { $0.id == uuid }
        )
        guard let record = try modelContext.fetch(descriptor).first else {
            throw AppleWalletToolError.passNotFound(trimmed)
        }
        return record
    }

    @MainActor
    private func fileURL(for record: WalletPassRecord) throws -> URL {
        if let relative = record.exportedFileRelativePath?.trimmingCharacters(in: .whitespacesAndNewlines),
           relative.isEmpty == false {
            return try WalletPassFileStore.baseDirectoryURL().appendingPathComponent((relative as NSString).lastPathComponent)
        }
        return try WalletPassFileStore.fileURL(for: record.id)
    }

    @MainActor
    private func decodedDraft(from record: WalletPassRecord) throws -> WalletPassDraft {
        let data = Data(record.payloadJSON.utf8)
        return try JSONDecoder().decode(WalletPassDraft.self, from: data)
    }

    @MainActor
    private func currentSignerConfiguration() throws -> WalletSignerConfiguration {
        let settings = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        return try WalletPassSettingsResolver.signerConfiguration(from: settings)
    }

    private func encodedDraftString(_ draft: WalletPassDraft) throws -> String {
        let data = try JSONEncoder().encode(draft)
        return String(decoding: data, as: UTF8.self)
    }

    private func resolvedTemplate(from rawValue: String?) throws -> WalletPassTemplateKind {
        let normalized = (rawValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.isEmpty {
            return .generic
        }
        guard let template = WalletPassTemplateKind(rawValue: normalized) else {
            throw AppleWalletToolError.unsupportedTemplate(normalized)
        }
        return template
    }

    private func resolvedDraft(
        from request: AppleWalletToolRequest,
        template: WalletPassTemplateKind,
        existing: WalletPassDraft?
    ) throws -> WalletPassDraft {
        let draft = WalletPassDraft(
            templateKind: template,
            title: normalizedString(request.title) ?? existing?.title ?? "",
            subtitle: normalizedString(request.subtitle) ?? existing?.subtitle ?? "",
            content: normalizedString(request.content) ?? existing?.content ?? "",
            auxiliaryText: normalizedString(request.auxiliaryText) ?? existing?.auxiliaryText ?? "",
            backContent: normalizedString(request.backContent) ?? existing?.backContent ?? "",
            qrCodeMessage: normalizedString(request.qrCodeMessage) ?? existing?.qrCodeMessage ?? "",
            barcodeFormat: WalletBarcodeFormat(rawValue: normalizedString(request.barcodeFormat) ?? existing?.barcodeFormat.rawValue ?? WalletBarcodeFormat.qr.rawValue) ?? .qr,
            backgroundColorHex: normalizedString(request.backgroundColorHex) ?? existing?.backgroundColorHex ?? template.defaultBackgroundColorHex,
            foregroundColorHex: normalizedString(request.foregroundColorHex) ?? existing?.foregroundColorHex ?? "#FFFFFF",
            labelColorHex: normalizedString(request.labelColorHex) ?? existing?.labelColorHex ?? "#E5E7EB",
            expirationDate: normalizedString(request.expirationDate) ?? existing?.expirationDate,
            relevantDate: normalizedString(request.relevantDate) ?? existing?.relevantDate,
            sharingProhibited: request.sharingProhibited ?? existing?.sharingProhibited ?? false
        )

        guard draft.title.isEmpty == false else {
            throw AppleWalletToolError.missingTitle
        }
        guard draft.content.isEmpty == false else {
            throw AppleWalletToolError.missingContent
        }
        guard draft.qrCodeMessage.isEmpty == false else {
            throw AppleWalletToolError.missingQRCode
        }
        guard isValidHexColor(draft.backgroundColorHex) else {
            throw AppleWalletToolError.invalidColor(draft.backgroundColorHex)
        }
        guard isValidHexColor(draft.foregroundColorHex) else {
            throw AppleWalletToolError.invalidColor(draft.foregroundColorHex)
        }
        guard isValidHexColor(draft.labelColorHex) else {
            throw AppleWalletToolError.invalidColor(draft.labelColorHex)
        }
        _ = try isoDate(from: draft.expirationDate)
        _ = try isoDate(from: draft.relevantDate)
        return draft
    }

    private func normalizedString(_ rawValue: String?) -> String? {
        guard let rawValue else {
            return nil
        }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "" : trimmed
    }

    @MainActor
    private func reconcileStoredPassStatuses(records: [WalletPassRecord]) throws -> [WalletPassRecord] {
        var didChange = false

        for record in records {
            let hasFile = (try? fileURL(for: record))
                .map { FileManager.default.fileExists(atPath: $0.path) }
                ?? false

            switch (hasFile, record.status) {
            case (true, .exportMissing):
                record.status = .ready
                record.lastErrorMessage = nil
                record.updatedAt = .now
                didChange = true
            case (false, .ready):
                record.status = .exportMissing
                record.lastErrorMessage = AppleWalletToolError.exportUnavailable.localizedDescription
                record.updatedAt = .now
                didChange = true
            default:
                break
            }
        }

        if didChange {
            try modelContext.save()
        }

        return records
    }

    private func generatePassFile(
        recordID: UUID,
        serialNumber: String,
        draft: WalletPassDraft,
        signer: WalletSignerConfiguration,
        outputURL: URL
    ) throws {
        let passJSON = try buildPassJSON(
            recordID: recordID,
            serialNumber: serialNumber,
            draft: draft,
            signer: signer
        )
        let icon = try generatePassImageData(
            title: draft.title,
            subtitle: draft.subtitle.isEmpty ? draft.templateKind.displayName : draft.subtitle,
            size: CGSize(width: 160, height: 160)
        )
        let icon2x = try generatePassImageData(
            title: draft.title,
            subtitle: draft.subtitle.isEmpty ? draft.templateKind.displayName : draft.subtitle,
            size: CGSize(width: 320, height: 320)
        )
        let logo = try generatePassImageData(
            title: draft.title,
            subtitle: draft.content,
            size: CGSize(width: 320, height: 100)
        )
        let logo2x = try generatePassImageData(
            title: draft.title,
            subtitle: draft.content,
            size: CGSize(width: 640, height: 200)
        )
        let manifestEntries: [(String, Data)] = [
            ("pass.json", passJSON),
            ("icon.png", icon),
            ("icon@2x.png", icon2x),
            ("logo.png", logo),
            ("logo@2x.png", logo2x)
        ]
        let manifest = try buildManifest(entries: manifestEntries)
        let signature = try signManifest(manifest, signer: signer)

        let archiveEntries = manifestEntries.map { SimpleZipArchive.Entry(path: $0.0, data: $0.1) } + [
            .init(path: "manifest.json", data: manifest),
            .init(path: "signature", data: signature)
        ]
        let archiveData = try SimpleZipArchive.makeArchive(entries: archiveEntries)
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }
        try archiveData.write(to: outputURL, options: .atomic)
    }

    private func buildPassJSON(
        recordID: UUID,
        serialNumber: String,
        draft: WalletPassDraft,
        signer: WalletSignerConfiguration
    ) throws -> Data {
        var object: [String: Any] = [
            "formatVersion": 1,
            "passTypeIdentifier": signer.passTypeIdentifier,
            "serialNumber": serialNumber,
            "teamIdentifier": signer.teamIdentifier,
            "organizationName": signer.organizationName,
            "description": draft.content,
            "logoText": draft.title,
            "backgroundColor": draft.backgroundColorHex,
            "foregroundColor": draft.foregroundColorHex,
            "labelColor": draft.labelColorHex,
            "sharingProhibited": draft.sharingProhibited,
            "barcodes": [[
                "format": draft.barcodeFormat.rawValue,
                "message": draft.qrCodeMessage,
                "messageEncoding": "utf-8",
                "altText": draft.subtitle.isEmpty ? draft.title : draft.subtitle
            ]],
            "barcode": [
                "format": draft.barcodeFormat.rawValue,
                "message": draft.qrCodeMessage,
                "messageEncoding": "utf-8",
                "altText": draft.subtitle.isEmpty ? draft.title : draft.subtitle
            ],
            "associatedStoreIdentifiers": [],
            "userInfo": [
                "nexusPassID": recordID.uuidString.lowercased(),
                "nexusTemplateID": draft.templateKind.rawValue
            ]
        ]

        if let expiration = try isoDateString(from: draft.expirationDate) {
            object["expirationDate"] = expiration
        }
        if let relevant = try isoDateString(from: draft.relevantDate) {
            object["relevantDate"] = relevant
        }

        let fields = makeFieldLayout(for: draft)
        object[draft.templateKind.rawValue] = fields
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .prettyPrinted])
    }

    private func makeFieldLayout(for draft: WalletPassDraft) -> [String: Any] {
        var layout: [String: Any] = [
            "primaryFields": [
                field(key: "title", label: AppLocalization.string("Title", default: "Title"), value: draft.title)
            ],
            "secondaryFields": [
                field(key: "content", label: AppLocalization.string("Content", default: "Content"), value: draft.content)
            ]
        ]

        if draft.subtitle.isEmpty == false {
            layout["headerFields"] = [
                field(key: "subtitle", label: AppLocalization.string("Subtitle", default: "Subtitle"), value: draft.subtitle)
            ]
        }
        if draft.auxiliaryText.isEmpty == false {
            layout["auxiliaryFields"] = [
                field(key: "auxiliary", label: AppLocalization.string("Details", default: "Details"), value: draft.auxiliaryText)
            ]
        }
        if draft.backContent.isEmpty == false {
            layout["backFields"] = [
                field(key: "back", label: AppLocalization.string("More Info", default: "More Info"), value: draft.backContent)
            ]
        }
        return layout
    }

    private func field(key: String, label: String, value: String) -> [String: Any] {
        [
            "key": key,
            "label": label,
            "value": value
        ]
    }

    private func buildManifest(entries: [(String, Data)]) throws -> Data {
        let manifestObject = Dictionary(uniqueKeysWithValues: entries.map { path, data in
            (path, Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined())
        })
        return try JSONSerialization.data(withJSONObject: manifestObject, options: [.sortedKeys, .prettyPrinted])
    }

    private func signManifest(_ manifest: Data, signer: WalletSignerConfiguration) throws -> Data {
#if os(macOS)
        let identity = try importedIdentity(p12Data: signer.signerP12Data, password: signer.signerPassword)
        guard let wwdrCertificate = SecCertificateCreateWithData(nil, signer.wwdrCertificateData as CFData) else {
            throw AppleWalletToolError.invalidWWDRCertificate
        }

        var encoder: WalletCMSEncoder?
        let createStatus = WalletCMSEncoderCreate(&encoder)
        guard createStatus == errSecSuccess, let encoder else {
            throw AppleWalletToolError.invalidCertificate
        }
        guard WalletCMSEncoderAddSigners(encoder, identity) == errSecSuccess else {
            throw AppleWalletToolError.invalidCertificate
        }
        let supportingCerts = [wwdrCertificate] as CFArray
        guard WalletCMSEncoderAddSupportingCerts(encoder, supportingCerts) == errSecSuccess else {
            throw AppleWalletToolError.invalidWWDRCertificate
        }
        guard WalletCMSEncoderSetHasDetachedContent(encoder, true) == errSecSuccess else {
            throw AppleWalletToolError.invalidCertificate
        }
        let updateStatus = manifest.withUnsafeBytes { bytes in
            guard let baseAddress = bytes.baseAddress else {
                return errSecParam
            }
            return WalletCMSEncoderUpdateContent(encoder, baseAddress, manifest.count)
        }
        guard updateStatus == errSecSuccess else {
            throw AppleWalletToolError.invalidCertificate
        }

        var encoded: CFData?
        guard WalletCMSEncoderCopyEncodedContent(encoder, &encoded) == errSecSuccess,
              let encoded else {
            throw AppleWalletToolError.invalidCertificate
        }
        return encoded as Data
#else
        throw AppleWalletToolError.unavailableOnCurrentPlatform
#endif
    }

    private func importedIdentity(p12Data: Data, password: String) throws -> SecIdentity {
        let options = [kSecImportExportPassphrase as String: password]
        var imported: CFArray?
        let status = SecPKCS12Import(p12Data as CFData, options as CFDictionary, &imported)
        guard status == errSecSuccess,
              let items = imported as? [[String: Any]],
              let first = items.first,
              let identityValue = first[kSecImportItemIdentity as String] else {
            throw AppleWalletToolError.invalidCertificate
        }
        guard CFGetTypeID(identityValue as CFTypeRef) == SecIdentityGetTypeID() else {
            throw AppleWalletToolError.invalidCertificate
        }
        return identityValue as! SecIdentity
    }

    private func passDictionary(_ record: WalletPassRecord) -> [String: Any] {
        [
            "id": record.id.uuidString,
            "title": record.title,
            "templateID": record.templateKind.rawValue,
            "templateTitle": record.templateKind.displayName,
            "serialNumber": record.serialNumber,
            "description": record.passDescription,
            "barcodeMessage": record.barcodeMessage,
            "status": record.status.rawValue,
            "updatedAt": ISO8601DateFormatter().string(from: record.updatedAt),
            "filePath": (try? fileURL(for: record).path) ?? ""
        ]
    }

    private func jsonData(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    private func isoDateString(from rawValue: String?) throws -> String? {
        guard let date = try isoDate(from: rawValue) else {
            return nil
        }
        return ISO8601DateFormatter().string(from: date)
    }

    private func isoDate(from rawValue: String?) throws -> Date? {
        guard let rawValue else {
            return nil
        }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else {
            return nil
        }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: trimmed) {
            return date
        }

        let dayFormatter = DateFormatter()
        dayFormatter.calendar = Calendar(identifier: .gregorian)
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = TimeZone(secondsFromGMT: 0)
        dayFormatter.dateFormat = "yyyy-MM-dd"
        if let date = dayFormatter.date(from: trimmed) {
            return date
        }
        throw AppleWalletToolError.invalidDate(trimmed)
    }

    private func isValidHexColor(_ value: String) -> Bool {
        value.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil
    }

    private func generatePassImageData(title: String, subtitle: String, size: CGSize) throws -> Data {
        let content = WalletPassArtworkView(
            title: title,
            subtitle: subtitle
        )
        let renderer = ImageRenderer(content: content.frame(width: size.width, height: size.height))
        renderer.scale = 2
        guard let cgImage = renderer.cgImage else {
            throw AppleWalletToolError.exportUnavailable
        }
        let opaque = Self.strippingAlpha(from: cgImage)
#if os(macOS)
        let bitmap = NSBitmapImageRep(cgImage: opaque)
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            throw AppleWalletToolError.exportUnavailable
        }
        return data
#elseif os(iOS)
        let image = UIImage(cgImage: opaque)
        guard let data = image.pngData() else {
            throw AppleWalletToolError.exportUnavailable
        }
        return data
#else
        throw AppleWalletToolError.exportUnavailable
#endif
    }

    private static func strippingAlpha(from source: CGImage) -> CGImage {
        let colorSpace = source.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: source.width,
            height: source.height,
            bitsPerComponent: source.bitsPerComponent,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return source
        }
        context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        return context.makeImage() ?? source
    }
}

private struct WalletPassArtworkView: View {
    let title: String
    let subtitle: String

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.09, green: 0.16, blue: 0.34),
                    Color(red: 0.05, green: 0.45, blue: 0.78)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "wallet.pass.fill")
                        .font(.system(size: 28, weight: .bold))
                    Text("Nexus")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                }
                .foregroundStyle(.white)

                Spacer(minLength: 0)

                Text(title)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                if subtitle.isEmpty == false {
                    Text(subtitle)
                        .font(.system(size: 16, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.85))
                        .lineLimit(2)
                }
            }
            .padding(18)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
