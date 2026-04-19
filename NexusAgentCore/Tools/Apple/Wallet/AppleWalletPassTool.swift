import Foundation
import SwiftData
#if canImport(FoundationModels)
import FoundationModels
#endif

#if canImport(FoundationModels)
struct AppleWalletPassTool: Tool {
    let name = AgentToolName.appleWallet.rawValue
    let description = "Create, update, export, and manage signed Apple Wallet passes from allowed templates in the app's wallet settings."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Action to perform: list_templates, list_passes, create_pass, update_pass, export_pass, or delete_pass")
        var action: String

        @Guide(description: "Existing pass identifier for update, export, or delete actions")
        var passID: String?

        @Guide(description: "Wallet template identifier such as generic, eventTicket, coupon, or storeCard")
        var templateID: String?

        @Guide(description: "The main pass title shown on the pass")
        var title: String?

        @Guide(description: "Short subtitle shown near the top of the pass")
        var subtitle: String?

        @Guide(description: "Primary content shown in the pass body")
        var content: String?

        @Guide(description: "Optional auxiliary detail text")
        var auxiliaryText: String?

        @Guide(description: "Optional back-of-pass detail text")
        var backContent: String?

        @Guide(description: "QR or barcode message content provided by the user")
        var qrCodeMessage: String?

        @Guide(description: "Barcode format: PKBarcodeFormatQR, PKBarcodeFormatPDF417, PKBarcodeFormatAztec, or PKBarcodeFormatCode128")
        var barcodeFormat: String?

        @Guide(description: "Optional background color in #RRGGBB")
        var backgroundColorHex: String?

        @Guide(description: "Optional foreground color in #RRGGBB")
        var foregroundColorHex: String?

        @Guide(description: "Optional label color in #RRGGBB")
        var labelColorHex: String?

        @Guide(description: "Optional expiration date in ISO 8601 or yyyy-MM-dd")
        var expirationDate: String?

        @Guide(description: "Optional relevant date in ISO 8601 or yyyy-MM-dd")
        var relevantDate: String?

        @Guide(description: "Whether the pass should block sharing")
        var sharingProhibited: Bool?
    }

    func call(arguments: Arguments) async throws -> String {
        let requestObject: [String: Any] = [
            "action": arguments.action,
            "passID": arguments.passID ?? NSNull(),
            "templateID": arguments.templateID ?? NSNull(),
            "title": arguments.title ?? NSNull(),
            "subtitle": arguments.subtitle ?? NSNull(),
            "content": arguments.content ?? NSNull(),
            "auxiliaryText": arguments.auxiliaryText ?? NSNull(),
            "backContent": arguments.backContent ?? NSNull(),
            "qrCodeMessage": arguments.qrCodeMessage ?? NSNull(),
            "barcodeFormat": arguments.barcodeFormat ?? NSNull(),
            "backgroundColorHex": arguments.backgroundColorHex ?? NSNull(),
            "foregroundColorHex": arguments.foregroundColorHex ?? NSNull(),
            "labelColorHex": arguments.labelColorHex ?? NSNull(),
            "expirationDate": arguments.expirationDate ?? NSNull(),
            "relevantDate": arguments.relevantDate ?? NSNull(),
            "sharingProhibited": arguments.sharingProhibited ?? NSNull()
        ]
        let inputJSON = try JSONSerialization.data(withJSONObject: requestObject, options: [.sortedKeys])
        let toolCallID = try? await bridge.startToolCall(name: name, inputJSON: inputJSON)

        do {
            let result = try await bridge.executeWalletTool(
                AppleWalletToolRequest(
                    action: arguments.action,
                    passID: arguments.passID,
                    templateID: arguments.templateID,
                    title: arguments.title,
                    subtitle: arguments.subtitle,
                    content: arguments.content,
                    auxiliaryText: arguments.auxiliaryText,
                    backContent: arguments.backContent,
                    qrCodeMessage: arguments.qrCodeMessage,
                    barcodeFormat: arguments.barcodeFormat,
                    backgroundColorHex: arguments.backgroundColorHex,
                    foregroundColorHex: arguments.foregroundColorHex,
                    labelColorHex: arguments.labelColorHex,
                    expirationDate: arguments.expirationDate,
                    relevantDate: arguments.relevantDate,
                    sharingProhibited: arguments.sharingProhibited
                )
            )

            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: result.outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: result.resultSummary
                )
            }
            return result.outputText
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .appleWallet,
                fallbackReason: "Check Wallet settings, signing configuration, and tool permissions, then try again.",
                error: error
            )
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .failed,
                    outputJSON: nil,
                    errorCode: failure.code,
                    errorText: failure.message,
                    resultSummary: nil
                )
            }
            return failure.message
        }
    }
}
#endif
