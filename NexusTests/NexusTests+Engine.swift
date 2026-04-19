import Foundation
import SwiftData
import Testing
@testable import Nexus


@MainActor
extension NexusTests {
    @Test func localConversationEngineWritesAssistantLifecycleDurably() async throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let shellCommandApprovalStore = ShellCommandApprovalStore()

        let conversation = try store.createConversation(title: "Runtime Test")
        guard let branchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let engine = LocalConversationEngine(
            modelContext: context,
            store: store,
            projectionService: DefaultConversationProjectionService(modelContext: context),
            router: LocalAgentRouter(),
            planner: LocalAgentPlanner(modelContext: context),
            toolExecutor: NoOpToolExecutor(),
            summarizer: NoOpCheckpointSummarizer(),
            modelService: StaticAIModelService(responseText: "Local stub response: Draft a plan")
        )

        let result = try await engine.submitUserMessage(
            conversationID: conversation.id,
            branchID: branchID,
            text: "Draft a plan",
            shellCommandApprovalStore: shellCommandApprovalStore
        )
        let conversationID = conversation.id

        let transcript = try DefaultConversationProjectionService(modelContext: context)
            .projectTranscript(conversationID: conversation.id, branchID: branchID)
        let turns = try context.fetch(
            FetchDescriptor<Turn>(predicate: #Predicate { $0.conversationID == conversationID })
        )

        #expect(result.summary == nil)
        #expect(transcript.count == 2)
        #expect(transcript.last?.role == .assistant)
        #expect(transcript.last?.status == .complete)
        #expect(transcript.last?.displayText == "Local stub response: Draft a plan")
        #expect(turns.map(\.id).contains(result.userTurnID))
        #expect(turns.map(\.id).contains(result.assistantTurnID))
        #expect(turns.first(where: { $0.id == result.assistantTurnID })?.status == .complete)
    }

    @Test func localConversationEnginePersistsGenerationRunAndCheckpoint() async throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let shellCommandApprovalStore = ShellCommandApprovalStore()

        let conversation = try store.createConversation(title: "Checkpoint Test")
        guard let branchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let engine = LocalConversationEngine(
            modelContext: context,
            store: store,
            projectionService: DefaultConversationProjectionService(modelContext: context),
            router: LocalAgentRouter(),
            planner: LocalAgentPlanner(modelContext: context),
            toolExecutor: NoOpToolExecutor(),
            summarizer: LocalCheckpointSummarizer(
                store: store,
                modelContext: context,
                minimumTurns: 2,
                modelIdentifier: "test-summary"
            ),
            modelService: StaticAIModelService(responseText: "Local stub response: Create a summary checkpoint")
        )

        let result = try await engine.submitUserMessage(
            conversationID: conversation.id,
            branchID: branchID,
            text: "Create a summary checkpoint",
            shellCommandApprovalStore: shellCommandApprovalStore
        )
        let conversationID = conversation.id

        let turns = try context.fetch(
            FetchDescriptor<Turn>(predicate: #Predicate { $0.conversationID == conversationID })
        )
        let generationRuns = try context.fetch(FetchDescriptor<GenerationRun>())
        let checkpoints = try context.fetch(FetchDescriptor<SummaryCheckpoint>())

        #expect(generationRuns.count == 1)
        #expect(generationRuns.first?.turnID == result.assistantTurnID)
        #expect(generationRuns.first?.finishReason == .completed)
        #expect(generationRuns.first?.endedAt != nil)
        #expect(generationRuns.first?.tokenCountInput != nil)
        #expect(generationRuns.first?.tokenCountOutput != nil)
        #expect(checkpoints.count == 1)
        #expect(checkpoints.first?.conversationID == conversation.id)
        #expect(checkpoints.first?.branchID == branchID)
        #expect(checkpoints.first?.summaryText.hasPrefix("Checkpoint summary:") == true)
        #expect(conversation.lastSummaryID == checkpoints.first?.id)
        #expect(turns.first(where: { $0.id == result.assistantTurnID })?.generationRunID == generationRuns.first?.id)
        #expect(turns.first(where: { $0.id == result.assistantTurnID })?.summaryCheckpointID == checkpoints.first?.id)
    }

    @Test func textAttachmentsAreAutoInlinedIntoModelInput() throws {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("txt")
        try "line one\nline two".write(to: fileURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let rendered = ConversationAttachment.renderedModelInputText(
            message: "Summarize this file",
            attachments: [
                ConversationAttachment(
                    displayName: fileURL.lastPathComponent,
                    resolvedPath: fileURL.path(percentEncoded: false),
                    fileSizeBytes: 17,
                    contentType: "public.plain-text"
                )
            ]
        )

        #expect(rendered.contains("Attachments:"))
        #expect(rendered.contains("Automatic Attachment Text Reads:"))
        #expect(rendered.contains(#"<tool_message name="auto_attachment_text_reader">"#))
        #expect(rendered.contains("line one\nline two"))
    }

    @Test func localConversationEngineDoesNotRouteAgainstAssistantPlaceholder() async throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let shellCommandApprovalStore = ShellCommandApprovalStore()

        let conversation = try store.createConversation(title: "Route Context")
        guard let branchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: branchID,
            role: .user,
            text: "Existing turn",
            status: .complete
        )

        let engine = LocalConversationEngine(
            modelContext: context,
            store: store,
            projectionService: DefaultConversationProjectionService(modelContext: context),
            router: LocalAgentRouter(),
            planner: LocalAgentPlanner(modelContext: context),
            toolExecutor: NoOpToolExecutor(),
            summarizer: NoOpCheckpointSummarizer(),
            modelService: StaticAIModelService(responseText: "Local stub response: Follow up")
        )

        let result = try await engine.submitUserMessage(
            conversationID: conversation.id,
            branchID: branchID,
            text: "Follow up",
            shellCommandApprovalStore: shellCommandApprovalStore
        )
        let transcript = try DefaultConversationProjectionService(modelContext: context)
            .projectTranscript(conversationID: conversation.id, branchID: branchID)

        #expect(transcript.count == 3)
        #expect(transcript.last?.id == result.assistantTurnID)
        #expect(transcript.last?.displayText == "Local stub response: Follow up")
    }

    @Test func localConversationEngineSendsAutoInlinedTextAttachmentContentToModel() async throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let shellCommandApprovalStore = ShellCommandApprovalStore()

        let conversation = try store.createConversation(title: "Attachment Inline")
        guard let branchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("txt")
        try "captured attachment body".write(to: fileURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let modelService = CapturingAIModelService(responseText: "ok")
        let engine = LocalConversationEngine(
            modelContext: context,
            store: store,
            projectionService: DefaultConversationProjectionService(modelContext: context),
            router: LocalAgentRouter(),
            planner: LocalAgentPlanner(modelContext: context),
            toolExecutor: NoOpToolExecutor(),
            summarizer: NoOpCheckpointSummarizer(),
            modelService: modelService
        )

        _ = try await engine.submitUserMessage(
            conversationID: conversation.id,
            branchID: branchID,
            text: "Use attachment",
            attachments: [
                ConversationAttachment(
                    displayName: fileURL.lastPathComponent,
                    resolvedPath: fileURL.path(percentEncoded: false),
                    fileSizeBytes: 22,
                    contentType: "text/plain"
                )
            ],
            shellCommandApprovalStore: shellCommandApprovalStore
        )

        let request = try #require(await modelService.lastRequest)
        #expect(request.normalizedInput.contains("Use attachment"))
        #expect(request.normalizedInput.contains("Automatic Attachment Text Reads:"))
        #expect(request.normalizedInput.contains("captured attachment body"))
    }

    @Test func localConversationEngineTreatsDeletedAssistantTurnAsCancellation() async throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let shellCommandApprovalStore = ShellCommandApprovalStore()

        let conversation = try store.createConversation(title: "Delete During Stream")
        guard let branchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let modelService = StreamingChunksAIModelService(chunks: ["First chunk", "First chunk and second chunk"])
        let engine = LocalConversationEngine(
            modelContext: context,
            store: store,
            projectionService: DefaultConversationProjectionService(modelContext: context),
            router: LocalAgentRouter(),
            planner: LocalAgentPlanner(modelContext: context),
            toolExecutor: NoOpToolExecutor(),
            summarizer: NoOpCheckpointSummarizer(),
            modelService: modelService
        )

        var deleted = false
        try await #expect(throws: CancellationError.self) {
            try await engine.submitUserMessage(
                conversationID: conversation.id,
                branchID: branchID,
                text: "Trigger deletion",
                shellCommandApprovalStore: shellCommandApprovalStore,
                onAssistantTextUpdate: { assistantTurnID, _ in
                    guard deleted == false else {
                        return
                    }
                    deleted = true
                    let deletionService = ConversationDeletionService(modelContext: context)
                    _ = try? deletionService.deleteNode(
                        conversationID: conversation.id,
                        branchID: branchID,
                        turnID: assistantTurnID
                    )
                }
            )
        }
    }

    @Test func localConversationEngineMarksEmptyResponsesAsFailed() async throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let shellCommandApprovalStore = ShellCommandApprovalStore()

        let conversation = try store.createConversation(title: "Failure Classification")
        guard let branchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let engine = LocalConversationEngine(
            modelContext: context,
            store: store,
            projectionService: DefaultConversationProjectionService(modelContext: context),
            router: LocalAgentRouter(),
            planner: LocalAgentPlanner(modelContext: context),
            toolExecutor: NoOpToolExecutor(),
            summarizer: NoOpCheckpointSummarizer(),
            modelService: StaticAIModelService(responseText: "   ")
        )

        try await #expect(throws: ModelServiceError.self) {
            try await engine.submitUserMessage(
                conversationID: conversation.id,
                branchID: branchID,
                text: "Trigger empty response",
                shellCommandApprovalStore: shellCommandApprovalStore
            )
        }

        let generationRuns = try context.fetch(FetchDescriptor<GenerationRun>())
        let turns = try context.fetch(FetchDescriptor<Turn>())
            .filter { $0.conversationID == conversation.id }

        #expect(generationRuns.count == 1)
        #expect(generationRuns.first?.finishReason == .failed)
        #expect(turns.last?.status == .failed)
        #expect(turns.last?.contentPreview == ModelServiceError.emptyResponse.errorDescription)
    }

    @Test func assistantResponseClassifierTreatsStructuredToolCallsAsAuthoritative() async throws {
        let engine = StaticConversationEngineFactory.make()
        let classification = try engine._testingClassifyAssistantResponse(
            rawContent: "Let me check that.",
            reasoningText: "trace",
            toolCalls: [
                OpenAIAgentToolCall(
                    id: "call_1",
                    type: "function",
                    function: OpenAIAgentToolFunctionCall(
                        name: "appleReminders",
                        arguments: "{}"
                    )
                )
            ]
        )

        #expect(classification.kind == "structured_tool_calls")
        #expect(classification.visibleText == "Let me check that.")
        #expect(classification.reasoningText == "trace")
    }

    @Test func assistantResponseClassifierTreatsReasoningOnlyPayloadAsProgress() async throws {
        let engine = StaticConversationEngineFactory.make()
        let classification = try engine._testingClassifyAssistantResponse(
            rawContent: " ",
            reasoningText: "trace",
            toolCalls: nil
        )

        #expect(classification.kind == "reasoning_only")
        #expect(classification.visibleText.isEmpty)
        #expect(classification.reasoningText == "trace")
    }

    @Test func assistantResponseClassifierTreatsSanitizedVisibleTextAsFinalAnswer() async throws {
        let engine = StaticConversationEngineFactory.make()
        let classification = try engine._testingClassifyAssistantResponse(
            rawContent: "The answer is 42.",
            reasoningText: "trace",
            toolCalls: nil
        )

        #expect(classification.kind == "final_answer")
        #expect(classification.visibleText == "The answer is 42.")
        #expect(classification.reasoningText == "trace")
    }

    @Test func modelServiceErrorEmptyResponseHasStableUserFacingText() {
        #expect(
            ModelServiceError.emptyResponse.errorDescription == "The model returned an empty response."
        )
    }

    @Test func generationFailedLabelIsLocalizedThroughSharedAccessor() {
        #expect(AppLocalization.generationFailedLabel == "Generation failed.")
    }

    @Test func projectedTurnDisplaysFailedFallbackWhenContentIsBlank() {
        let turn = ProjectedTurn(
            id: UUID(),
            role: .assistant,
            status: .failed,
            createdAt: .now,
            contentPreview: "",
            parts: []
        )

        #expect(turn.displayText == AppLocalization.generationFailedLabel)
    }

    @Test func openAIEmptyResponseDetectionIgnoresReasoningAndToolCalls() async throws {
        let engine = StaticConversationEngineFactory.make()

        #expect(
            engine._testingIsOpenAIResponseMessageEmpty(
                OpenAIAgentResponseMessage(
                    content: nil,
                    reasoningContent: nil,
                    toolCalls: nil
                )
            )
        )
        #expect(
            engine._testingIsOpenAIResponseMessageEmpty(
                OpenAIAgentResponseMessage(
                    content: " ",
                    reasoningContent: "trace",
                    toolCalls: nil
                )
            ) == false
        )
        #expect(
            engine._testingIsOpenAIResponseMessageEmpty(
                OpenAIAgentResponseMessage(
                    content: " ",
                    reasoningContent: nil,
                    toolCalls: [
                        OpenAIAgentToolCall(
                            id: "call_1",
                            type: "function",
                            function: OpenAIAgentToolFunctionCall(
                                name: "appleReminders",
                                arguments: "{}"
                            )
                        )
                    ]
                )
            ) == false
        )
    }

    @Test func openAIToolArgumentsAllowBlankPayloads() async throws {
        let engine = StaticConversationEngineFactory.make()
        let dictionary = try engine.openAIToolArgumentsDictionary(from: "   ")
        #expect(dictionary.isEmpty)
    }

    @Test func activitySnapshotPersistsLatestContinuationState() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let activityService = SwiftDataActivityContinuationService(modelContext: context)

        let conversation = try store.createConversation(title: "Activity Test")
        guard let branchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let turn = try store.appendTurn(
            conversationID: conversation.id,
            branchID: branchID,
            role: .user,
            text: "Anchor",
            status: .complete
        )

        let firstSnapshot = try activityService.saveSnapshot(
            conversationID: conversation.id,
            branchID: branchID,
            turnID: nil,
            scrollAnchor: nil
        )
        let updatedSnapshot = try activityService.saveSnapshot(
            conversationID: conversation.id,
            branchID: branchID,
            turnID: turn.id,
            scrollAnchor: turn.id.uuidString
        )
        let snapshots = try context.fetch(FetchDescriptor<ActivitySnapshot>())
        let activity = activityService.makeUserActivity(from: updatedSnapshot)

        #expect(snapshots.count == 1)
        #expect(firstSnapshot.id == updatedSnapshot.id)
        #expect(updatedSnapshot.turnID == turn.id)
        #expect(updatedSnapshot.scrollAnchor == turn.id.uuidString)
        #expect(activity.activityType == ActivityContinuationKey.activityType)
        #expect(activity.userInfo?[ActivityContinuationKey.conversationID] as? String == conversation.id.uuidString)
        #expect(activity.userInfo?[ActivityContinuationKey.branchID] as? String == branchID.uuidString)
    }

    @Test func mergeServiceCreatesMergeRecordAndContinuationBranch() async throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)
        let projection = DefaultConversationProjectionService(modelContext: context)

        let conversation = try store.createConversation(title: "Merge Test")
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
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .assistant,
            text: "Main branch answer",
            status: .complete
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: fork.id,
            role: .assistant,
            text: "Fork branch answer",
            status: .complete
        )

        let mergeService = LocalMergeService(
            modelContext: context,
            projectionService: projection,
            branchResolver: resolver,
            conversationStore: store,
            modelService: StaticAIModelService(responseText: "Merged assistant continuation")
        )
        let record = try await mergeService.merge(
            conversationID: conversation.id,
            branchAID: mainBranchID,
            branchBID: fork.id,
            headTurnAID: nil,
            headTurnBID: nil,
            explanation: nil
        )

        let records = try context.fetch(FetchDescriptor<MergeRecord>())
        let mergedBranches = try context.fetch(FetchDescriptor<Branch>())
            .filter { $0.conversationID == conversation.id && $0.type == .mergeResult }
        guard let mergedBranchID = record.mergedBranchID else {
            Issue.record("Merged branch was not created")
            return
        }
        let mergedTranscript = try projection.projectTranscript(
            conversationID: conversation.id,
            branchID: mergedBranchID
        )

        #expect(records.count == 1)
        #expect(record.status == .completed)
        #expect(record.strategy == .syntheticContinuation)
        #expect(record.sourceHeadTurnAID != nil)
        #expect(record.sourceHeadTurnBID != nil)
        #expect(mergedBranches.contains(where: { $0.id == mergedBranchID }))
        #expect(conversation.primaryBranchID == mergedBranchID)
        #expect(mergedTranscript.last?.role == .assistant)
        #expect(mergedTranscript.last?.displayText == "Merged assistant continuation")
    }

    @Test func mergeServiceRejectsIdenticalBranchIDs() async throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let projection = DefaultConversationProjectionService(modelContext: context)
        let resolver = DefaultBranchResolver(modelContext: context)

        let conversation = try store.createConversation(title: "Invalid Merge")
        guard let mainBranchID = conversation.primaryBranchID else {
            Issue.record("Primary branch was not created")
            return
        }

        let mergeService = LocalMergeService(
            modelContext: context,
            projectionService: projection,
            branchResolver: resolver,
            conversationStore: store,
            modelService: StaticAIModelService(responseText: "Unused")
        )

        try await #expect(throws: MergeServiceError.self) {
            try await mergeService.merge(
                conversationID: conversation.id,
                branchAID: mainBranchID,
                branchBID: mainBranchID,
                headTurnAID: nil,
                headTurnBID: nil,
                explanation: nil
            )
        }
    }

    @Test func conversationGraphProjectsTurnsEdgesAndMergeNodes() async throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)

        let conversation = try store.createConversation(title: "Graph Test")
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
        let fork = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            name: "Fork",
            type: .manualFork,
            makePrimary: false
        )
        let mainReply = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .assistant,
            text: "Main reply",
            status: .complete
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: fork.id,
            role: .assistant,
            text: "Fork reply",
            status: .complete
        )

        let mergeService = LocalMergeService(
            modelContext: context,
            projectionService: DefaultConversationProjectionService(modelContext: context),
            branchResolver: resolver,
            conversationStore: store,
            modelService: StaticAIModelService(responseText: "Merged graph continuation")
        )
        _ = try await mergeService.merge(
            conversationID: conversation.id,
            branchAID: mainBranchID,
            branchBID: fork.id,
            headTurnAID: nil,
            headTurnBID: nil,
            explanation: nil
        )

        let graph = try DefaultConversationGraphService(modelContext: context)
            .projectGraph(conversationID: conversation.id)

        #expect(graph.nodes.count == 4)
        #expect(graph.edges.count == 4)
        #expect(graph.nodes.contains(where: { $0.turnID == root.id && $0.depth == 0 }))
        #expect(graph.nodes.contains(where: { $0.turnID == mainReply.id && $0.depth == 1 }))
        #expect(graph.nodes.contains(where: { $0.isMergeNode }))
        #expect(graph.edges.contains(where: { $0.isSecondaryMergeParent }))
    }

    @Test func conversationGraphReusesLanesForNonOverlappingBranchDepths() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let resolver = DefaultBranchResolver(modelContext: context)

        let conversation = try store.createConversation(title: "Packed Graph")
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
            text: "Depth 1",
            status: .complete
        )
        let depthTwo = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .user,
            text: "Depth 2",
            status: .complete
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: mainBranchID,
            role: .assistant,
            text: "Depth 3",
            status: .complete
        )

        let earlyBranch = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            headTurnID: root.id,
            name: "Early",
            type: .manualFork,
            makePrimary: false
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: earlyBranch.id,
            role: .assistant,
            text: "Early fork",
            status: .complete
        )

        let lateBranch = try resolver.createBranch(
            conversationID: conversation.id,
            from: mainBranchID,
            headTurnID: depthTwo.id,
            name: "Late",
            type: .manualFork,
            makePrimary: false
        )
        _ = try store.appendTurn(
            conversationID: conversation.id,
            branchID: lateBranch.id,
            role: .assistant,
            text: "Late fork",
            status: .complete
        )

        let graph = try DefaultConversationGraphService(modelContext: context)
            .projectGraph(conversationID: conversation.id)

        #expect(graph.lanes[earlyBranch.id] == graph.lanes[lateBranch.id])
        #expect(Set(graph.lanes.values).count < graph.lanes.count)
    }

}
