import Foundation
import SwiftData

enum ActivityContinuationKey {
    static let activityVersion = "activityVersion"
    static let activityType = "com.nexus.conversation.continuation"
    static let routePayload = "routePayload"
    static let branchID = "branchID"
    static let conversationTitle = "conversationTitle"
    static let conversationID = "conversationID"
    static let scrollAnchor = "scrollAnchor"
    static let turnID = "turnID"
}

struct ConversationRoute: Codable, Sendable, Equatable {
    let conversationID: UUID
    let branchID: UUID
    let turnID: UUID?
    let scrollAnchor: String?
}

protocol ActivityContinuationService {
    @discardableResult
    func saveSnapshot(
        conversationID: UUID,
        branchID: UUID,
        turnID: UUID?,
        scrollAnchor: String?
    ) throws -> ActivitySnapshot

    func makeUserActivity(from snapshot: ActivitySnapshot) -> NSUserActivity
    func makeUserActivity(from route: ConversationRoute) -> NSUserActivity
    func makeUserActivity(from route: ConversationRoute, title: String?) -> NSUserActivity
    func route(from userActivity: NSUserActivity) -> ConversationRoute?
}

struct SwiftDataActivityContinuationService: ActivityContinuationService {
    let modelContext: ModelContext

    @discardableResult
    func saveSnapshot(
        conversationID: UUID,
        branchID: UUID,
        turnID: UUID?,
        scrollAnchor: String? = nil
    ) throws -> ActivitySnapshot {
        let existing = try modelContext.fetch(
            FetchDescriptor<ActivitySnapshot>(
                predicate: #Predicate { $0.conversationID == conversationID }
            )
        ).first

        let snapshot = existing ?? ActivitySnapshot(
            conversationID: conversationID,
            branchID: branchID,
            turnID: turnID,
            scrollAnchor: scrollAnchor
        )
        snapshot.branchID = branchID
        snapshot.turnID = turnID
        snapshot.scrollAnchor = scrollAnchor
        snapshot.createdAt = .now

        if existing == nil {
            modelContext.insert(snapshot)
        }

        try modelContext.save()
        return snapshot
    }

    func makeUserActivity(from snapshot: ActivitySnapshot) -> NSUserActivity {
        makeUserActivity(
            from: ConversationRoute(
                conversationID: snapshot.conversationID,
                branchID: snapshot.branchID,
                turnID: snapshot.turnID,
                scrollAnchor: snapshot.scrollAnchor
            )
        )
    }

    func makeUserActivity(from route: ConversationRoute) -> NSUserActivity {
        makeUserActivity(from: route, title: nil)
    }

    func makeUserActivity(from route: ConversationRoute, title: String?) -> NSUserActivity {
        let activity = NSUserActivity(activityType: ActivityContinuationKey.activityType)
        Self.configure(activity: activity, using: route, title: title)
        return activity
    }

    func route(from userActivity: NSUserActivity) -> ConversationRoute? {
        Self.route(from: userActivity)
    }
}

extension SwiftDataActivityContinuationService {
    static func configure(activity: NSUserActivity, using route: ConversationRoute, title: String? = nil) {
        let resolvedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let activityTitle = resolvedTitle?.isEmpty == false
            ? AppLocalization.format("Continue %@", default: "Continue %@", resolvedTitle ?? "")
            : AppLocalization.string("Continue Conversation", default: "Continue Conversation")
        let routePayload = encodedRoutePayload(for: route)
        activity.title = activityTitle
        activity.requiredUserInfoKeys = []
        activity.userInfo = nil
        activity.targetContentIdentifier = routePayload
        activity.persistentIdentifier = routePayload
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = false
        activity.needsSave = true
#if os(iOS)
        activity.isEligibleForPrediction = false
#endif
    }

    static func route(from userActivity: NSUserActivity) -> ConversationRoute? {
        if let targetContentIdentifier = userActivity.targetContentIdentifier,
           let route = decodedRoutePayload(targetContentIdentifier) {
            return route
        }

        if let persistentIdentifier = userActivity.persistentIdentifier,
           let route = decodedRoutePayload(persistentIdentifier) {
            return route
        }

        guard let userInfo = userActivity.userInfo,
              let version = userInfo[ActivityContinuationKey.activityVersion] as? Int,
              version >= 1,
              let conversationIDValue = (userInfo[ActivityContinuationKey.conversationID] as? String)
                ?? userActivity.targetContentIdentifier,
              let branchIDValue = userInfo[ActivityContinuationKey.branchID] as? String,
              let conversationID = UUID(uuidString: conversationIDValue),
              let branchID = UUID(uuidString: branchIDValue) else {
            return nil
        }

        let turnIDValue = userInfo[ActivityContinuationKey.turnID] as? String
        let scrollAnchor = userInfo[ActivityContinuationKey.scrollAnchor] as? String

        return ConversationRoute(
            conversationID: conversationID,
            branchID: branchID,
            turnID: turnIDValue.flatMap(UUID.init(uuidString:)),
            scrollAnchor: scrollAnchor?.isEmpty == true ? nil : scrollAnchor
        )
    }

    private nonisolated static func encodedRoutePayload(for route: ConversationRoute) -> String {
        let scrollAnchor = route.scrollAnchor ?? ""
        let turnID = route.turnID?.uuidString ?? ""
        return [
            String(1),
            route.conversationID.uuidString,
            route.branchID.uuidString,
            turnID,
            scrollAnchor
        ]
        .map(escapeRoutePayloadComponent)
        .joined(separator: "|")
    }

    private nonisolated static func decodedRoutePayload(_ payload: String) -> ConversationRoute? {
        let components = splitEscapedRoutePayload(payload)
        guard components.count == 5,
              components[0] == "1",
              let conversationID = UUID(uuidString: components[1]),
              let branchID = UUID(uuidString: components[2]) else {
            return nil
        }

        let turnID = components[3].isEmpty ? nil : UUID(uuidString: components[3])
        let scrollAnchor = components[4].isEmpty ? nil : components[4]
        return ConversationRoute(
            conversationID: conversationID,
            branchID: branchID,
            turnID: turnID,
            scrollAnchor: scrollAnchor
        )
    }

    private nonisolated static func escapeRoutePayloadComponent(_ component: String) -> String {
        component
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "|", with: "\\|")
    }

    private nonisolated static func splitEscapedRoutePayload(_ payload: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var isEscaping = false

        for character in payload {
            if isEscaping {
                current.append(character)
                isEscaping = false
                continue
            }

            if character == "\\" {
                isEscaping = true
                continue
            }

            if character == "|" {
                parts.append(current)
                current = ""
                continue
            }

            current.append(character)
        }

        if isEscaping {
            current.append("\\")
        }

        parts.append(current)
        return parts
    }
}
