import Foundation
import SwiftData
import Testing
@testable import Nexus


@MainActor
extension NexusTests {
    @Test func conversationProjectionFollowsSelectedBranchHistory() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)
        let projection = DefaultConversationProjectionService(modelContext: context)

        let conversation = try store.createConversation(title: "Test")
        guard let mainBranchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .user,
            text: "Root user message",
            status: .complete
        )
        let fork = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            name: "Fork",
            type: .manualFork,
            makePrimary: false
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .user,
            text: "Main continuation",
            status: .complete
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: fork.id,
            role: .user,
            text: "Fork continuation",
            status: .complete
        )

        let mainTranscript = try projection.projectTranscript(conversationID: conversation.id, branchID: mainBranchID)
        let forkTranscript = try projection.projectTranscript(conversationID: conversation.id, branchID: fork.id)

        #expect(mainTranscript.map(\.displayText) == ["Root user message", "Main continuation"])
        #expect(forkTranscript.map(\.displayText) == ["Root user message", "Fork continuation"])
    }

    @Test func projectionCanStopAtSelectedEarlierTurnAndForkFromIt() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)
        let projection = DefaultConversationProjectionService(modelContext: context)

        let conversation = try store.createConversation(title: "Selection Test")
        guard let mainBranchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let root = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .user,
            text: "Root",
            status: .complete
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .assistant,
            text: "Head reply",
            status: .complete
        )

        let partialTranscript = try projection.projectTranscript(
            conversationID: conversation.id,
            branchID: mainBranchID,
            headTurnID: root.id
        )
        let fork = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            headTurnID: root.id,
            name: "Fork from Root",
            type: .manualFork,
            makePrimary: true
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: fork.id,
            role: .user,
            text: "Continued from root",
            status: .complete
        )

        let forkTranscript = try projection.projectTranscript(
            conversationID: conversation.id,
            branchID: fork.id
        )

        #expect(partialTranscript.map(\.displayText) == ["Root"])
        #expect(forkTranscript.map(\.displayText) == ["Root", "Continued from root"])
        #expect(conversation.primaryBranchID == fork.id)
    }

    @Test func creatingContinuationBranchFromMiddleTurnPreservesThatTurnAsHead() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)

        let conversation = try store.createConversation(title: "Mid Branch")
        guard let mainBranchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let first = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .user,
            text: "First",
            status: .complete
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .assistant,
            text: "Second",
            status: .complete
        )

        let continuation = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            headTurnID: first.id,
            name: "Continuation",
            type: .manualFork,
            makePrimary: true
        )

        #expect(continuation.headTurnID == first.id)
        #expect(conversation.primaryBranchID == continuation.id)
    }

    @Test func creatingContinuationBranchFromSameHeadCanReuseExistingBranch() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)

        let conversation = try store.createConversation(title: "Reuse Branch")
        guard let mainBranchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let root = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .user,
            text: "Root",
            status: .complete
        )
        let existing = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            headTurnID: root.id,
            name: "Existing",
            type: .manualFork,
            makePrimary: false
        )
        let conversationID = conversation.id

        let branches = try context.fetch(
            FetchDescriptor<Branch>(predicate: #Predicate { $0.conversationID == conversationID })
        )
        let reused = branches.first {
            $0.id != mainBranchID &&
            $0.headTurnID == root.id &&
            $0.type != .mergeResult
        }

        #expect(reused?.id == existing.id)
        #expect(branches.count == 2)
    }

    @Test func projectionRejectsContinuationTurnOutsideSelectedBranchHistory() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)
        let projection = DefaultConversationProjectionService(modelContext: context)

        let conversation = try store.createConversation(title: "Invalid Continuation")
        guard let mainBranchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .user,
            text: "Root",
            status: .complete
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .assistant,
            text: "Main head",
            status: .complete
        )

        let fork = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            name: "Fork",
            type: .manualFork,
            makePrimary: false
        )
        let forkTurn = try store.appendTurn(
            conversationID: conversation.id,
            branchID: fork.id,
            role: .assistant,
            text: "Fork head",
            status: .complete
        )

        #expect(throws: ConversationDataError.self) {
            try projection.projectTranscript(
                conversationID: conversation.id,
                branchID: mainBranchID,
                headTurnID: forkTurn.id
            )
        }
    }

    @Test func branchCreationRejectsHeadOutsideSourceBranchHistory() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)

        let conversation = try store.createConversation(title: "Invalid Fork")
        guard let mainBranchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .user,
            text: "Root",
            status: .complete
        )
        let fork = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            name: "Fork",
            type: .manualFork,
            makePrimary: false
        )
        let forkTurn = try store.appendTurn(
            conversationID: conversation.id,
            branchID: fork.id,
            role: .assistant,
            text: "Fork head",
            status: .complete
        )

        #expect(throws: ConversationDataError.self) {
            try resolver.createBranch(
                conversationID: conversation.id,
                from: mainBranchID,
                headTurnID: forkTurn.id,
                name: "Invalid",
                type: .manualFork,
                makePrimary: false
            )
        }
    }

    @Test func branchCreationCanExplicitlyForkFromEmptyHead() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)
        let projection = DefaultConversationProjectionService(modelContext: context)

        let conversation = try store.createConversation(title: "Empty Head Fork")
        guard let mainBranchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .user,
            text: "Original first message",
            status: .complete
        )

        let retryBranch = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            headTurnID: nil,
            name: "Retry",
            type: .recovery,
            makePrimary: true,
            allowEmptyHead: true
        )

        let transcript = try projection.projectTranscript(
            conversationID: conversation.id,
            branchID: retryBranch.id
        )

        #expect(retryBranch.headTurnID == nil)
        #expect(transcript.isEmpty)
        #expect(conversation.primaryBranchID == retryBranch.id)
    }

    @Test func freshBranchCreationDoesNotReuseExistingBranchAtSameParentHead() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)
        let projection = DefaultConversationProjectionService(modelContext: context)

        let conversation = try store.createConversation(title: "Retry Parent Branch")
        guard let mainBranchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .user,
            text: "Root",
            status: .complete
        )
        let assistant = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .assistant,
            text: "Assistant",
            status: .complete
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .user,
            text: "Retry me",
            status: .complete
        )

        let existing = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            headTurnID: assistant.id,
            name: "Existing Retry",
            type: .manualFork,
            makePrimary: false
        )

        let freshRetry = try resolver.createFreshBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            headTurnID: assistant.id,
            name: "Fresh Retry",
            type: .recovery,
            makePrimary: true
        )

        let transcript = try projection.projectTranscript(
            conversationID: conversation.id,
            branchID: freshRetry.id
        )
        let conversationID = conversation.id
        let branches = try context.fetch(
            FetchDescriptor<Branch>(predicate: #Predicate { $0.conversationID == conversationID })
        )

        #expect(existing.id != freshRetry.id)
        #expect(freshRetry.headTurnID == assistant.id)
        #expect(transcript.map(\.displayText) == ["Root", "Assistant"])
        #expect(branches.count == 3)
        #expect(conversation.primaryBranchID == freshRetry.id)
    }

    @Test func settingPrimaryBranchKeepsOnlyOnePrimary() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)

        let conversation = try store.createConversation(title: "Test")
        guard let mainBranchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let fork = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            name: "Fork",
            type: .manualFork,
            makePrimary: false
        )
        try resolver.setPrimaryBranch(conversationID: conversation.id, branchID: fork.id)
        let conversationID = conversation.id

        let branches = try context.fetch(
            FetchDescriptor<Branch>(predicate: #Predicate { $0.conversationID == conversationID })
        )

        #expect(branches.filter { $0.isPrimary }.count == 1)
        #expect(branches.first(where: { $0.id == fork.id })?.isPrimary == true)
        #expect(branches.first(where: { $0.id == mainBranchID })?.isPrimary == false)
        #expect(conversation.primaryBranchID == fork.id)
    }

}
