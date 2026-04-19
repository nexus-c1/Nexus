import Combine
import Foundation

@MainActor
final class NexusAppIntentRoutingController: ObservableObject {
    @Published private(set) var pendingActionToken = 0

    private var pendingActions: [NexusAppIntentAction] = []

    func enqueue(_ action: NexusAppIntentAction) {
        pendingActions.append(action)
        pendingActionToken += 1
    }

    func drainPendingActions() -> [NexusAppIntentAction] {
        let actions = pendingActions
        pendingActions.removeAll()
        return actions
    }
}

enum NexusAppIntentAction: Equatable {
    case openConversation(id: UUID, initialMessage: String?)
    case openProject(id: UUID)
}
