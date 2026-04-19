import Combine
import SwiftUI

@MainActor
final class ConversationCommandController: ObservableObject {
    @Published var hasConversationSelection = false
    @Published var canOpenMap = false
    @Published var canForkBranch = false
    @Published var canSendMessage = false

    @Published var newConversationRequestToken = 0
    @Published var openMapRequestToken = 0
    @Published var forkBranchRequestToken = 0
    @Published var sendMessageRequestToken = 0

    private var rootStateUpdateID = 0
    private var detailStateUpdateID = 0

    func updateRootState(hasConversationSelection: Bool) {
        rootStateUpdateID += 1
        let updateID = rootStateUpdateID

        Task { @MainActor in
            guard updateID == self.rootStateUpdateID else {
                return
            }
            guard self.hasConversationSelection != hasConversationSelection else {
                if !hasConversationSelection {
                    self.applyDetailState(
                        canOpenMap: false,
                        canForkBranch: false,
                        canSendMessage: false
                    )
                }
                return
            }

            self.hasConversationSelection = hasConversationSelection
            if !hasConversationSelection {
                self.applyDetailState(
                    canOpenMap: false,
                    canForkBranch: false,
                    canSendMessage: false
                )
            }
        }
    }

    func updateDetailState(canOpenMap: Bool, canForkBranch: Bool, canSendMessage: Bool) {
        detailStateUpdateID += 1
        let updateID = detailStateUpdateID

        Task { @MainActor in
            guard updateID == self.detailStateUpdateID else {
                return
            }
            guard
                self.canOpenMap != canOpenMap ||
                self.canForkBranch != canForkBranch ||
                self.canSendMessage != canSendMessage
            else {
                return
            }

            self.applyDetailState(
                canOpenMap: canOpenMap,
                canForkBranch: canForkBranch,
                canSendMessage: canSendMessage
            )
        }
    }

    func requestNewConversation() {
        newConversationRequestToken += 1
    }

    func requestOpenMap() {
        openMapRequestToken += 1
    }

    func requestForkBranch() {
        forkBranchRequestToken += 1
    }

    func requestSendMessage() {
        sendMessageRequestToken += 1
    }

    private func applyDetailState(canOpenMap: Bool, canForkBranch: Bool, canSendMessage: Bool) {
        self.canOpenMap = canOpenMap
        self.canForkBranch = canForkBranch
        self.canSendMessage = canSendMessage
    }
}

struct ConversationCommands: Commands {
    @ObservedObject var controller: ConversationCommandController

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button(AppLocalization.string("New Chat", default: "New Chat")) {
                controller.requestNewConversation()
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
        }

        CommandMenu(AppLocalization.string("Conversation", default: "Conversation")) {
            Button(AppLocalization.string("Open Map", default: "Open Map")) {
                controller.requestOpenMap()
            }
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(!controller.canOpenMap)

            Button(AppLocalization.string("New Branch", default: "New Branch")) {
                controller.requestForkBranch()
            }
            .keyboardShortcut("b", modifiers: [.command, .shift])
            .disabled(!controller.canForkBranch)

            Button(AppLocalization.string("Send Message", default: "Send Message")) {
                controller.requestSendMessage()
            }
            .keyboardShortcut(.return, modifiers: [.command, .shift])
            .disabled(!controller.canSendMessage)
        }
    }
}
