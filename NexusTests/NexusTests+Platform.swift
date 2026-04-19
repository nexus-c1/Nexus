import Foundation
import SwiftData
import Testing
@testable import Nexus


@MainActor
extension NexusTests {
    @Test func huggingFaceRootNormalizationRejectsUnsupportedSchemes() {
        #expect(HuggingFaceSourceConfiguration.normalizedRootString("huggingface.co") == "https://huggingface.co")
        #expect(HuggingFaceSourceConfiguration.normalizedRootString("ftp://huggingface.co/models") == "https://huggingface.co")
        #expect(HuggingFaceSourceConfiguration.resolvedRootURL(from: "file:///tmp/models")?.absoluteString == "https://huggingface.co")
    }

    @Test func shellCommandApprovalCancellationClearsPendingRequest() async {
        let store = ShellCommandApprovalStore()
        let task = Task {
            try await store.requestApproval(
                command: "echo test",
                summary: "Run echo test",
                suggestedPrefixRule: nil
            )
        }

        await Task.yield()
        #expect(store.pendingRequest != nil)

        task.cancel()
        _ = await task.result

        #expect(store.pendingRequest == nil)
    }

    @Test func localRuntimeValidatedRemoteDownloadURLRejectsUnsupportedSchemes() {
        #expect(LocalRuntimeLibraryService.validatedRemoteDownloadURL("https://example.com/model.gguf") != nil)
        #expect(LocalRuntimeLibraryService.validatedRemoteDownloadURL("file:///tmp/model.gguf") == nil)
        #expect(LocalRuntimeLibraryService.validatedRemoteDownloadURL("ftp://example.com/model.gguf") == nil)
        #expect(LocalRuntimeLibraryService.validatedRemoteDownloadURL("/relative/model.gguf") == nil)
    }

    @Test func webRequestToolRejectsLocalAndPrivateNetworkTargets() throws {
#if canImport(FoundationModels)
        #expect(try WebRequestTool.validatedURL("https://example.com/data.json").host(percentEncoded: false) == "example.com")
        #expect(throws: WebRequestToolError.self) {
            try WebRequestTool.validatedURL("http://localhost:8080")
        }
        #expect(throws: WebRequestToolError.self) {
            try WebRequestTool.validatedURL("http://127.0.0.1:8080")
        }
        #expect(throws: WebRequestToolError.self) {
            try WebRequestTool.validatedURL("http://192.168.1.20/status")
        }
        #expect(throws: WebRequestToolError.self) {
            try WebRequestTool.validatedURL("http://[::1]/status")
        }
#endif
    }

    @Test func localRuntimeCreateDownloadEntryResetsImportedStateWhenReused() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let existing = LocalRuntimeModelAsset(
            displayName: "Imported Model",
            runtimeModelIdentifier: "sample-model",
            origin: .importedFile,
            installState: .installed,
            localFilePath: "/tmp/sample-model.gguf",
            sourceLabel: "Imported File",
            downloadError: "old error",
            sizeBytes: 42,
            expectedSizeBytes: 42,
            downloadedBytes: 42,
            downloadProgress: 1
        )
        context.insert(existing)
        try context.save()

        let updated = try LocalRuntimeLibraryService.createDownloadEntry(
            displayName: "Sample Model",
            runtimeModelIdentifier: "sample-model",
            downloadURL: "https://example.com/models/sample-model.gguf",
            sourceLabel: "Test Source",
            detailsText: "Fresh entry",
            modelContext: context
        )

        #expect(updated.id == existing.id)
        #expect(updated.origin == .manualDownload)
        #expect(updated.installState == .available)
        #expect(updated.downloadURL == "https://example.com/models/sample-model.gguf")
        #expect(updated.localFilePath == nil)
        #expect(updated.downloadError == nil)
        #expect(updated.sizeBytes == nil)
        #expect(updated.expectedSizeBytes == nil)
        #expect(updated.downloadedBytes == 0)
        #expect(updated.downloadProgress == 0)
    }

    @Test func localRuntimeImportModelClearsStaleDownloadMetadataAndCapturesFileSize() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let sourceURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("sample-model-\(UUID().uuidString).gguf")
        let sourceData = Data("12345".utf8)
        try sourceData.write(to: sourceURL)
        defer {
            try? FileManager.default.removeItem(at: sourceURL)
        }

        let existing = LocalRuntimeModelAsset(
            displayName: "Sample Model",
            runtimeModelIdentifier: "sample-model",
            origin: .manualDownload,
            installState: .failed,
            downloadURL: "https://example.com/models/sample-model.gguf",
            sourceLabel: "Remote",
            downloadError: "network failed",
            sizeBytes: nil,
            expectedSizeBytes: 99,
            downloadedBytes: 12,
            downloadProgress: 0.2
        )
        context.insert(existing)
        try context.save()

        let imported = try LocalRuntimeLibraryService.importModel(from: sourceURL, modelContext: context)
        defer {
            if let localFilePath = imported.localFilePath {
                try? FileManager.default.removeItem(atPath: localFilePath)
            }
        }

        #expect(imported.id == existing.id)
        #expect(imported.origin == .importedFile)
        #expect(imported.installState == .available)
        #expect(imported.downloadURL == nil)
        #expect(imported.localFilePath?.isEmpty == false)
        #expect(imported.sizeBytes == Int64(sourceData.count))
        #expect(imported.expectedSizeBytes == Int64(sourceData.count))
        #expect(imported.downloadedBytes == Int64(sourceData.count))
        #expect(imported.downloadProgress == 1)
        #expect(imported.downloadError == nil)
    }

    @Test func openAICompatibleProviderDisplayLabelUsesModelIdentifier() {
        #expect(
            ModelServiceSource.displayLabel(
                forProviderLabel: ModelServiceSource.openAICompatibleHTTP.providerLabel,
                modelIdentifier: "chatgpt-os4"
            ) == "chatgpt-os4"
        )
        #expect(
            ModelServiceSource.displayLabel(
                forProviderLabel: ModelServiceSource.foundationModels.providerLabel,
                modelIdentifier: "ignored"
            ) == "Foundation Model Framework"
        )
    }

    @Test func currentLocationToolSupportMatchesPlatform() {
#if os(macOS)
        #expect(AgentToolName.currentLocation.isSupportedOnCurrentPlatform == false)
        #expect(AgentToolName.localShellRuntime.isSupportedOnCurrentPlatform == true)
#else
        #expect(AgentToolName.currentLocation.isSupportedOnCurrentPlatform == true)
#endif
    }

    @Test func nearbyDisablingClearsSnapshotsAndPendingStopRoute() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let service = makeNearbyLiveStateService(container: container)
        let route = ConversationRoute(conversationID: UUID(), branchID: UUID(), turnID: UUID(), scrollAnchor: nil)

        service._testingApplyNearbyDiscoveryState(true)
        service._testingReceiveEnvelope(
            deviceID: "peer-device",
            peerDisplayName: "Peer A",
            conversationTitle: "Remote Chat",
            isGenerating: true,
            route: route,
            updatedAt: Date()
        )
        service._testingReceiveStopRequest(route: route)

        #expect(service.peerSnapshots.count == 1)
        #expect(service.incomingStopRoute == route)

        service._testingApplyNearbyDiscoveryState(false)

        #expect(service.isNearbyActive == false)
        #expect(service.peerSnapshots.isEmpty)
        #expect(service.incomingStopRoute == nil)
    }

    @Test func nearbyStaleSnapshotDoesNotReplaceNewerPeerSnapshot() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let service = makeNearbyLiveStateService(container: container)
        let newerDate = Date()
        let olderDate = newerDate.addingTimeInterval(-60)
        let newerRoute = ConversationRoute(conversationID: UUID(), branchID: UUID(), turnID: UUID(), scrollAnchor: nil)
        let olderRoute = ConversationRoute(conversationID: UUID(), branchID: UUID(), turnID: nil, scrollAnchor: nil)

        service._testingReceiveEnvelope(
            deviceID: "peer-device",
            peerDisplayName: "Peer A",
            conversationTitle: "Newest",
            isGenerating: true,
            route: newerRoute,
            updatedAt: newerDate
        )
        service._testingReceiveEnvelope(
            deviceID: "peer-device",
            peerDisplayName: "Peer A",
            conversationTitle: "Older",
            isGenerating: false,
            route: olderRoute,
            updatedAt: olderDate
        )

        #expect(service.peerSnapshots.count == 1)
        #expect(service.peerSnapshots.first?.conversationTitle == "Newest")
        #expect(service.peerSnapshots.first?.route == newerRoute)
        #expect(service.peerSnapshots.first?.updatedAt == newerDate)
    }

    @Test func nearbyRemoteConversationPresenceKeepsLatestSnapshotPerConversation() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let service = makeNearbyLiveStateService(container: container)
        let conversationID = UUID()
        let olderRoute = ConversationRoute(conversationID: conversationID, branchID: UUID(), turnID: nil, scrollAnchor: nil)
        let newerRoute = ConversationRoute(conversationID: conversationID, branchID: UUID(), turnID: UUID(), scrollAnchor: nil)

        service._testingReceiveEnvelope(
            deviceID: "peer-one",
            peerDisplayName: "Peer One",
            conversationTitle: "Older Presence",
            isGenerating: false,
            route: olderRoute,
            updatedAt: Date().addingTimeInterval(-120)
        )
        service._testingReceiveEnvelope(
            deviceID: "peer-two",
            peerDisplayName: "Peer Two",
            conversationTitle: "Latest Presence",
            isGenerating: true,
            route: newerRoute,
            updatedAt: Date()
        )

        let presences = service.remoteConversationPresences(excluding: [])

        #expect(presences.count == 1)
        #expect(presences.first?.conversationID == conversationID)
        #expect(presences.first?.branchID == newerRoute.branchID)
        #expect(presences.first?.title == "Latest Presence")
        #expect(presences.first?.peerDisplayName == "Peer Two")
        #expect(presences.first?.isGenerating == true)
    }

    @Test func appleLocalToolInvocationParserAcceptsDSMLFunctionCalls() throws {
        let engine = StaticConversationEngineFactory.make()
        let dsml = """
        让我搜索该信息：
        <|DSML|function_calls>
        <|DSML|invoke name="webRequest">
        <|DSML|parameter name="method" string="true">GET</|DSML|parameter>
        <|DSML|parameter name="url" string="true">https://example.com/docs</|DSML|parameter>
        </|DSML|invoke>
        </|DSML|function_calls>
        """

        let parsedInvocation = try engine._testingParseAppleLocalToolInvocation(from: dsml)
        let invocation = try #require(parsedInvocation)

        #expect(invocation.name == "webRequest")
        #expect(invocation.arguments["method"] as? String == "GET")
        #expect(invocation.arguments["url"] as? String == "https://example.com/docs")
    }

    @Test func appleLocalToolInvocationParserAcceptsPlainDSMLStyleFunctionCalls() throws {
        let engine = StaticConversationEngineFactory.make()
        let dsml = """
        <function_calls>
        <invoke name="webRequest">
        <parameter name="method" string="true">GET</parameter>
        <parameter name="url" string="true">https://example.com/docs</parameter>
        </invoke>
        </function_calls>
        """

        let parsedInvocation = try engine._testingParseAppleLocalToolInvocation(from: dsml)
        let invocation = try #require(parsedInvocation)

        #expect(invocation.name == "webRequest")
        #expect(invocation.arguments["method"] as? String == "GET")
        #expect(invocation.arguments["url"] as? String == "https://example.com/docs")
    }

    @Test func appleLocalToolInvocationParserAcceptsFullwidthDSMLPipes() throws {
        let engine = StaticConversationEngineFactory.make()
        let dsml = """
        <｜DSML｜function_calls>
        <｜DSML｜invoke name="localShellRuntime">
        <｜DSML｜parameter name="action" string="true">run_command</｜DSML｜parameter>
        <｜DSML｜parameter name="command" string="true">echo hello</｜DSML｜parameter>
        </｜DSML｜invoke>
        </｜DSML｜function_calls>
        """

        let parsedInvocation = try engine._testingParseAppleLocalToolInvocation(from: dsml)
        let invocation = try #require(parsedInvocation)

        #expect(invocation.name == "localShellRuntime")
        #expect(invocation.arguments["action"] as? String == "run_command")
        #expect(invocation.arguments["command"] as? String == "echo hello")
    }

    @Test func appleLocalToolInvocationParserAcceptsLeadInTextBeforeFullwidthDSML() throws {
        let engine = StaticConversationEngineFactory.make()
        let dsml = """
        Oh, I see! You want me to create a summary file in the workspace. Let me check what files are already there and create a summary file.

        <｜DSML｜function_calls>
        <｜DSML｜invoke name="localShellRuntime">
        <｜DSML｜parameter name="action" string="true">run_command</｜DSML｜parameter>
        <｜DSML｜parameter name="command" string="true">echo hello</｜DSML｜parameter>
        </｜DSML｜invoke>
        </｜DSML｜function_calls>
        """

        let parsedInvocation = try engine._testingParseAppleLocalToolInvocation(from: dsml)
        let invocation = try #require(parsedInvocation)

        #expect(invocation.name == "localShellRuntime")
        #expect(invocation.arguments["action"] as? String == "run_command")
        #expect(invocation.arguments["command"] as? String == "echo hello")
    }

    @Test func appleLocalToolInvocationParserAcceptsJSONFunctionCalls() throws {
        let engine = StaticConversationEngineFactory.make()
        let json = """
        {"tool":"webRequest","arguments":{"method":"GET","url":"https://example.com/docs"}}
        """

        let parsedInvocation = try engine._testingParseAppleLocalToolInvocation(from: json)
        let invocation = try #require(parsedInvocation)

        #expect(invocation.name == "webRequest")
        #expect(invocation.arguments["method"] as? String == "GET")
        #expect(invocation.arguments["url"] as? String == "https://example.com/docs")
    }

    @Test func assistantVisibleTextSanitizerRemovesRawDSMLToolMarkup() {
        let engine = StaticConversationEngineFactory.make()
        let raw = """
        让我搜索该信息：
        <|DSML|function_calls>
        <|DSML|invoke name="webRequest">
        <|DSML|parameter name="method" string="true">GET</|DSML|parameter>
        <|DSML|parameter name="url" string="true">https://example.com/docs</|DSML|parameter>
        </|DSML|invoke>
        </|DSML|function_calls>
        """

        #expect(engine._testingSanitizedAssistantVisibleText(from: raw).isEmpty)
    }

    @Test func assistantVisibleTextSanitizerRemovesFullwidthDSMLToolMarkup() {
        let engine = StaticConversationEngineFactory.make()
        let raw = """
        Let me do that.
        <｜DSML｜function_calls>
        <｜DSML｜invoke name="localShellRuntime">
        <｜DSML｜parameter name="action" string="true">run_command</｜DSML｜parameter>
        <｜DSML｜parameter name="command" string="true">echo hello</｜DSML｜parameter>
        </｜DSML｜invoke>
        </｜DSML｜function_calls>
        """

        #expect(engine._testingSanitizedAssistantVisibleText(from: raw).isEmpty)
    }

    @Test func assistantVisibleTextSanitizerRemovesLeadInPlanningTextBeforeFullwidthDSML() {
        let engine = StaticConversationEngineFactory.make()
        let raw = """
        Oh, I see! You want me to create a summary file in the workspace. Let me check what files are already there and create a summary file.

        <｜DSML｜function_calls>
        <｜DSML｜invoke name="localShellRuntime">
        <｜DSML｜parameter name="action" string="true">run_command</｜DSML｜parameter>
        <｜DSML｜parameter name="command" string="true">echo hello</｜DSML｜parameter>
        </｜DSML｜invoke>
        </｜DSML｜function_calls>
        """

        #expect(engine._testingSanitizedAssistantVisibleText(from: raw).isEmpty)
    }

    @Test func assistantVisibleTextSanitizerPreservesNormalAnswerText() {
        let engine = StaticConversationEngineFactory.make()
        let raw = "火山引擎提供免费额度，但具体额度会变化，建议查看官方文档。"

        #expect(engine._testingSanitizedAssistantVisibleText(from: raw) == raw)
    }

    @Test func appIntentConversationRankingPrefersExactThenProjectMatches() {
        let exact = NexusConversationEntity(
            id: UUID(),
            title: "Release Checklist",
            projectTitle: "Shipping",
            updatedAt: .now,
            primaryBranchID: UUID(),
            isPinned: false
        )
        let projectMatch = NexusConversationEntity(
            id: UUID(),
            title: "General Notes",
            projectTitle: "Release",
            updatedAt: .now.addingTimeInterval(-60),
            primaryBranchID: UUID(),
            isPinned: false
        )
        let noMatch = NexusConversationEntity(
            id: UUID(),
            title: "Budget Planning",
            projectTitle: "Finance",
            updatedAt: .now.addingTimeInterval(-120),
            primaryBranchID: UUID(),
            isPinned: false
        )

        let ranked = NexusAppIntentSupport.rankConversations([projectMatch, noMatch, exact], matching: "release checklist")

        #expect(ranked.map(\.id) == [exact.id])
    }

    @Test func appIntentProjectRankingMatchesPathWhenTitleDoesNot() {
        let titleMatch = NexusProjectEntity(
            id: UUID(),
            title: "Website Redesign",
            workspaceRootPath: "/tmp/projects/marketing",
            updatedAt: .now
        )
        let pathMatch = NexusProjectEntity(
            id: UUID(),
            title: "Notes",
            workspaceRootPath: "/tmp/projects/website-redesign",
            updatedAt: .now.addingTimeInterval(-30)
        )

        let ranked = NexusAppIntentSupport.rankProjects([pathMatch, titleMatch], matching: "website")

        #expect(ranked.map(\.id) == [titleMatch.id, pathMatch.id])
    }

    @Test func appIntentNormalizedQueryTrimsWhitespace() {
        #expect(NexusAppIntentSupport.normalizedQuery("  release plan \n") == "release plan")
    }

    @Test func appIntentRoutingControllerDrainsQueuedActionsInOrder() {
        let controller = NexusAppIntentRoutingController()
        let conversationID = UUID()
        let projectID = UUID()

        controller.enqueue(.openConversation(id: conversationID, initialMessage: "Hello"))
        controller.enqueue(.openProject(id: projectID))

        let actions = controller.drainPendingActions()

        #expect(actions == [
            .openConversation(id: conversationID, initialMessage: "Hello"),
            .openProject(id: projectID)
        ])
        #expect(controller.drainPendingActions().isEmpty)
    }

}
