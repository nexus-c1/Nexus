import Foundation
import SwiftData
import Testing
@testable import Nexus


@MainActor
extension NexusTests {
    @Test func chatArchiveRoundTripsConversationState() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)

        let conversation = try store.createConversation(title: "Archive Demo")
        guard let mainBranchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let root = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .user,
            text: "Root question",
            status: .complete
        )
        let assistant = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .assistant,
            text: "Root answer",
            status: .complete
        )
        let run = try store.startGenerationRun(
            turnID: assistant.id,
            modelProvider: "local",
            modelIdentifier: "stub-model",
            promptVersion: "v1",
            inferenceProfile: "test",
            seed: 42
        )
        try store.completeGenerationRun(
            runID: run.id,
            finishReason: .completed,
            tokenCountInput: 10,
            tokenCountOutput: 20
        )
        _ = try store.createSummaryCheckpoint(
            conversationID: conversation.id,
            branchID: mainBranchID,
            anchorTurnID: assistant.id,
            summaryText: "Checkpoint summary",
            tokenEstimate: 30,
            modelIdentifier: "stub-model"
        )

        let fork = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            headTurnID: root.id,
            name: "Alt Path",
            type: .manualFork,
            makePrimary: false
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: fork.id,
            role: .assistant,
            text: "Fork answer",
            status: .complete
        )

        let archiveService = ChatArchiveService(modelContext: context)
        let export = try archiveService.makeExportDocument(conversationID: conversation.id)
        #expect(export.filename == "Archive Demo.ncc")

        let archiveURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("ncc")
        try export.document.data.write(to: archiveURL)
        defer {
            try? FileManager.default.removeItem(at: archiveURL)
        }

        let importedConversation = try archiveService.importChat(from: archiveURL)
        let importedConversationID = importedConversation.id
        let importedBranches = try context.fetch(
            FetchDescriptor<Branch>(predicate: #Predicate { $0.conversationID == importedConversationID })
        )
        let importedTurns = try context.fetch(
            FetchDescriptor<Turn>(predicate: #Predicate { $0.conversationID == importedConversationID })
        )
        let importedTurnIDs = Set(importedTurns.map(\.id))
        let importedParts = try context.fetch(FetchDescriptor<MessagePart>())
            .filter { importedTurnIDs.contains($0.turnID) }
        let importedRuns = try context.fetch(FetchDescriptor<GenerationRun>())
            .filter { importedTurnIDs.contains($0.turnID) }
        let importedCheckpoints = try context.fetch(
            FetchDescriptor<SummaryCheckpoint>(predicate: #Predicate { $0.conversationID == importedConversationID })
        )

        #expect(importedConversation.title == "Archive Demo Imported")
        #expect(importedBranches.count == 2)
        #expect(importedTurns.count == 3)
        #expect(importedParts.count == 3)
        #expect(importedRuns.count == 1)
        #expect(importedCheckpoints.count == 1)
        #expect(importedConversation.lastSummaryID == importedCheckpoints.first?.id)
        #expect(importedBranches.contains(where: { $0.isPrimary }))
        #expect(importedTurns.contains(where: { $0.generationRunID == importedRuns.first?.id }))
        #expect(importedTurns.contains(where: { $0.summaryCheckpointID == importedCheckpoints.first?.id }))
    }

    @Test func chatArchiveImportRejectsBrokenReferences() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let initialConversationCount = try context.fetch(FetchDescriptor<Conversation>()).count

        let payload = """
        {
          "branches" : [
            {
              "conversationID" : "\(UUID().uuidString)",
              "createdAt" : "2026-03-18T00:00:00Z",
              "displayName" : "Main",
              "headTurnID" : null,
              "id" : "\(UUID().uuidString)",
              "isPrimary" : true,
              "parentBranchID" : null,
              "rootTurnID" : null,
              "type" : "normal",
              "updatedAt" : "2026-03-18T00:00:00Z"
            }
          ],
          "conversation" : {
            "archived" : false,
            "createdAt" : "2026-03-18T00:00:00Z",
            "id" : "\(UUID().uuidString)",
            "lastSummaryID" : null,
            "pinned" : false,
            "primaryBranchID" : "\(UUID().uuidString)",
            "schemaVersion" : 1,
            "title" : "Broken",
            "updatedAt" : "2026-03-18T00:00:00Z"
          },
          "exportedAt" : "2026-03-18T00:00:00Z",
          "formatVersion" : 1,
          "generationRuns" : [],
          "mergeRecords" : [],
          "messageParts" : [],
          "summaryCheckpoints" : [],
          "turns" : []
        }
        """
        let archive = try SimpleZipArchive.makeArchive(entries: [
            .init(path: "conversation.json", data: Data(payload.utf8))
        ])
        let archiveURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("ncc")
        try archive.write(to: archiveURL)
        defer {
            try? FileManager.default.removeItem(at: archiveURL)
        }

        let archiveService = ChatArchiveService(modelContext: context)

        #expect(throws: ChatTransferError.self) {
            try archiveService.importChat(from: archiveURL)
        }
        let finalConversationCount = try context.fetch(FetchDescriptor<Conversation>()).count
        #expect(finalConversationCount == initialConversationCount)
    }

    @Test func syncedChatUpsertRepairsTurnRoleWhenTimestampMatches() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")

        let conversation = try store.createConversation(title: "Sync Repair")
        guard let branchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let assistantTurn = try store.appendTurn(
            conversationID: conversation.id,
            branchID: branchID,
            role: .assistant,
            text: "Nearby maimai results",
            status: .complete
        )
        let assistantTurnID = assistantTurn.id
        let partDescriptor = FetchDescriptor<MessagePart>(predicate: #Predicate { $0.turnID == assistantTurnID })
        guard let part = try context.fetch(partDescriptor).first else {
            Issue.record("Message part was not created")
            return
        }
        guard let branch = try context.fetch(
            FetchDescriptor<Branch>(predicate: #Predicate { $0.id == branchID })
        ).first else {
            Issue.record("Branch was not created")
            return
        }

        assistantTurn.role = .user
        try context.save()

        let payload = ChatArchivePayload(
            exportedAt: assistantTurn.updatedAt,
            conversation: .init(from: conversation),
            branches: [.init(from: branch)],
            turns: [
                ChatArchivePayload.TurnRecord(
                    id: assistantTurn.id,
                    conversationID: assistantTurn.conversationID,
                    branchID: assistantTurn.branchID,
                    parentTurnID: assistantTurn.parentTurnID,
                    role: .assistant,
                    createdAt: assistantTurn.createdAt,
                    updatedAt: assistantTurn.updatedAt,
                    deviceID: assistantTurn.deviceID,
                    status: assistantTurn.status,
                    contentPreview: assistantTurn.contentPreview,
                    generationRunID: assistantTurn.generationRunID,
                    summaryCheckpointID: assistantTurn.summaryCheckpointID
                )
            ],
            messageParts: [.init(from: part)],
            generationRuns: [],
            summaryCheckpoints: [],
            mergeRecords: []
        )

        let service = ChatArchiveService(modelContext: context)
        let payloadData = try ChatArchiveCoders.encoder.encode(payload)
        _ = try service.upsertSyncedChatPayloadData(payloadData)

        guard let repairedTurn = try context.fetch(
            FetchDescriptor<Turn>(predicate: #Predicate { $0.id == assistantTurnID })
        ).first else {
            Issue.record("Turn disappeared after upsert")
            return
        }

        #expect(repairedTurn.role == .assistant)
    }
}
