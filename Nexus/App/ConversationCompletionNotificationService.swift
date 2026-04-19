import Foundation
import OSLog
#if os(macOS)
import AppKit
import UserNotifications
#elseif os(iOS)
import UIKit
import UserNotifications
#endif

@MainActor
final class ConversationCompletionNotificationService {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "ConversationNotifications")
    private static let categoryIdentifier = "nexus.conversation.reply"

#if os(macOS) || os(iOS)
    private let notificationCenter = UNUserNotificationCenter.current()
#endif

    func prepareAuthorizationIfNeeded() async {
#if os(macOS) || os(iOS)
        registerCategoriesIfNeeded()
        let settings = await notificationCenter.notificationSettings()
        Self.logger.info(
            "notification settings before auth request status=\(Self.describe(settings.authorizationStatus), privacy: .public) alert=\(Self.describe(settings.alertSetting), privacy: .public) sound=\(Self.describe(settings.soundSetting), privacy: .public) badge=\(Self.describe(settings.badgeSetting), privacy: .public)"
        )
        guard settings.authorizationStatus == .notDetermined else {
            return
        }

        do {
            let granted = try await notificationCenter.requestAuthorization(options: [.alert, .sound, .badge])
            let updatedSettings = await notificationCenter.notificationSettings()
            Self.logger.info(
                "notification authorization completed granted=\(granted, privacy: .public) status=\(Self.describe(updatedSettings.authorizationStatus), privacy: .public)"
            )
        } catch {
            Self.logger.error("notification authorization request failed error=\(error.localizedDescription, privacy: .public)")
        }
#endif
    }

    func notifyIfNeeded(
        conversationID: UUID,
        branchID: UUID,
        title: String,
        markdownReply: String
    ) async {
#if os(macOS) || os(iOS)
        registerCategoriesIfNeeded()
        let settings = await notificationCenter.notificationSettings()
#if os(macOS)
        let appStateDescription = Self.describe(NSApplication.shared.isActive)
#else
        let appStateDescription = Self.describe(UIApplication.shared.applicationState)
#endif
        Self.logger.info(
            "completion notification evaluation conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public) status=\(Self.describe(settings.authorizationStatus), privacy: .public) alert=\(Self.describe(settings.alertSetting), privacy: .public) sound=\(Self.describe(settings.soundSetting), privacy: .public) badge=\(Self.describe(settings.badgeSetting), privacy: .public) appState=\(appStateDescription, privacy: .public)"
        )
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            Self.logger.info("completion notification skipped reason=authorization conversation=\(conversationID.uuidString, privacy: .public)")
            return
        }
#if os(iOS)
        guard UIApplication.shared.applicationState != .active else {
            Self.logger.info("completion notification skipped reason=app_active conversation=\(conversationID.uuidString, privacy: .public)")
            return
        }
#endif

        let cleanedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedBody = Self.cleanedNotificationBody(from: markdownReply)
        guard cleanedTitle.isEmpty == false, cleanedBody.isEmpty == false else {
            Self.logger.info(
                "completion notification skipped reason=empty_content conversation=\(conversationID.uuidString, privacy: .public) titleLength=\(cleanedTitle.count, privacy: .public) bodyLength=\(cleanedBody.count, privacy: .public)"
            )
            return
        }

        let content = UNMutableNotificationContent()
        content.title = cleanedTitle
        content.body = cleanedBody
        content.sound = .default
        content.threadIdentifier = conversationID.uuidString
        content.categoryIdentifier = Self.categoryIdentifier
        content.userInfo = [
            "conversationID": conversationID.uuidString,
            "branchID": branchID.uuidString,
            "replyMarkdown": markdownReply,
            "replyPlain": cleanedBody
        ]

        let request = UNNotificationRequest(
            identifier: "nexus.reply.\(conversationID.uuidString).\(UUID().uuidString)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        )

        do {
            try await add(request)
            Self.logger.info(
                "completion notification scheduled conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public) request=\(request.identifier, privacy: .public) bodyLength=\(cleanedBody.count, privacy: .public)"
            )
        } catch {
            Self.logger.error("completion notification failed conversation=\(conversationID.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
        }
#endif
    }

    static func cleanedNotificationBody(from markdown: String) -> String {
        var text = markdown
            .replacingOccurrences(of: "\\r\\n", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
            .replacingOccurrences(of: "```[\\s\\S]*?```", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "`([^`]*)`", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "(?m)^#{1,6}\\s*", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?m)^\\s*[-*+]\\s+", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?m)^\\s*>\\s?", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\*\\*([^*]+)\\*\\*", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "__([^_]+)__", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "(?<!\\*)\\*([^*]+)\\*(?!\\*)", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "(?<!_)_([^_]+)_(?!_)", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "!\\[([^\\]]*)\\]\\(([^)]+)\\)", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "\\[([^\\]]+)\\]\\(([^)]+)\\)", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if text.count > 280 {
            let limitIndex = text.index(text.startIndex, offsetBy: 277)
            text = String(text[..<limitIndex]).trimmingCharacters(in: .whitespacesAndNewlines) + "..."
        }
        return text
    }

#if os(macOS) || os(iOS)
    private var category: UNNotificationCategory {
        UNNotificationCategory(
            identifier: Self.categoryIdentifier,
            actions: [],
            intentIdentifiers: [],
            options: []
        )
    }

    private func registerCategoriesIfNeeded() {
        notificationCenter.setNotificationCategories([category])
    }

    private func add(_ request: UNNotificationRequest) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            notificationCenter.add(request) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private static func describe(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .notDetermined:
            return "notDetermined"
        case .denied:
            return "denied"
        case .authorized:
            return "authorized"
        case .provisional:
            return "provisional"
        case .ephemeral:
            return "ephemeral"
        @unknown default:
            return "unknown"
        }
    }

    private static func describe(_ setting: UNNotificationSetting) -> String {
        switch setting {
        case .notSupported:
            return "notSupported"
        case .disabled:
            return "disabled"
        case .enabled:
            return "enabled"
        @unknown default:
            return "unknown"
        }
    }
#endif

#if os(iOS)
    private static func describe(_ state: UIApplication.State) -> String {
        switch state {
        case .active:
            return "active"
        case .inactive:
            return "inactive"
        case .background:
            return "background"
        @unknown default:
            return "unknown"
        }
    }
#endif

#if os(macOS)
    private static func describe(_ isActive: Bool) -> String {
        isActive ? "active" : "inactive"
    }
#endif
}
