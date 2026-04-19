import Foundation
import Combine
import OSLog

@MainActor
final class ConversationSessionController: ObservableObject {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "Continuity")

    @Published private(set) var currentRoute: ConversationRoute?
    @Published private(set) var incomingRoute: ConversationRoute?
    @Published private(set) var incomingRouteToken = 0

    var pendingConversationID: UUID? {
        incomingRoute?.conversationID
    }

    var pendingRoute: ConversationRoute? {
        incomingRoute
    }

    func updateCurrentRoute(_ route: ConversationRoute?) {
        guard currentRoute != route else {
            return
        }
        Self.logger.debug("updateCurrentRoute conversation=\(route?.conversationID.uuidString ?? "nil", privacy: .public) branch=\(route?.branchID.uuidString ?? "nil", privacy: .public) turn=\(route?.turnID?.uuidString ?? "nil", privacy: .public)")
        currentRoute = route
    }

    func handleIncomingRoute(_ route: ConversationRoute?) {
        guard incomingRoute != route else {
            return
        }
        Self.logger.debug("handleIncomingRoute conversation=\(route?.conversationID.uuidString ?? "nil", privacy: .public) branch=\(route?.branchID.uuidString ?? "nil", privacy: .public) turn=\(route?.turnID?.uuidString ?? "nil", privacy: .public)")
        incomingRoute = route
        incomingRouteToken += 1
    }

    func routeToApply(for conversationID: UUID) -> ConversationRoute? {
        guard let incomingRoute, incomingRoute.conversationID == conversationID else {
            return nil
        }

        return incomingRoute
    }

    func consumeIncomingRoute(for conversationID: UUID) {
        guard let incomingRoute, incomingRoute.conversationID == conversationID else {
            return
        }

        self.incomingRoute = nil
        Self.logger.debug("consumeIncomingRoute conversation=\(conversationID.uuidString, privacy: .public) branch=\(incomingRoute.branchID.uuidString, privacy: .public) turn=\(incomingRoute.turnID?.uuidString ?? "nil", privacy: .public)")
    }
}
