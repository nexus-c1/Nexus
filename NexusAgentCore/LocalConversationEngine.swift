import Foundation
import OSLog
import SwiftData
import Darwin
#if canImport(AVFAudio)
import AVFAudio
#endif
#if canImport(UIKit)
import UIKit
#endif
#if canImport(FoundationModels)
import FoundationModels
#endif

struct LocalConversationEngine {
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "ConversationEngine")
    static let softToolCallLimit = 50

    func isMissingTurnError(_ error: Error, turnID: UUID) -> Bool {
        guard case ConversationDataError.turnNotFound(let missingTurnID) = error else {
            return false
        }
        return missingTurnID == turnID
    }

    func generationFinishReason(for error: Error) -> FinishReason {
        error is CancellationError ? .interrupted : .failed
    }

    func assistantFailureText(for error: Error) -> String {
        if error is CancellationError {
            return AppLocalization.thinkingStoppedToken
        }
        return (error as? LocalizedError)?.errorDescription
            ?? error.localizedDescription
    }

    func assistantFailureStatus(for error: Error) -> TurnStatus {
        error is CancellationError ? .interrupted : .failed
    }

    func toolBudgetStopMessage(limit: Int) -> String {
        """
        You have already used \(limit) tool calls in this turn. Do not call any more tools. Use the tool results you already have and provide the best final answer now.
        """
    }

    func finalAnswerNoToolsReminderMessage() -> String {
        """
        Final answer only. Do not call any tools, do not emit tool markup, and do not name tools such as currentDateTime. Reply with plain natural language using only the tool results already available in the conversation.
        """
    }

    let modelContext: ModelContext
    let store: ConversationStore
    let projectionService: ConversationProjectionService
    let router: AgentRouter
    let planner: AgentPlanner
    let toolExecutor: ToolExecutor
    let summarizer: CheckpointSummarizer
    let modelService: AIModelCallingService

    func startAuditLLMCall(
        providerLabel: String,
        modelIdentifier: String,
        requestPayload: String
    ) async -> UUID? {
        await MainActor.run {
            try? AuditHistoryStore(modelContext: modelContext).startLLMCall(
                providerLabel: providerLabel,
                modelIdentifier: modelIdentifier,
                requestPayload: requestPayload
            ).id
        }
    }

    func completeAuditLLMCall(
        id: UUID?,
        status: AuditHistoryStatus,
        responsePayload: String?,
        errorText: String?
    ) async {
        guard let id else {
            return
        }
        await MainActor.run {
            try? AuditHistoryStore(modelContext: modelContext).completeEntry(
                id: id,
                status: status,
                responsePayload: responsePayload,
                errorText: errorText
            )
        }
    }

    @MainActor
    func resolvedConversationProviderDescriptor() throws -> ModelProviderDescriptor {
        let descriptor = try modelService.activeProviderDescriptor()
        let settings = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        let overrideIdentifier = (settings.normalResponseModelIdentifier ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard overrideIdentifier.isEmpty == false else {
            return descriptor
        }

        return ModelProviderDescriptor(
            source: descriptor.source,
            providerLabel: descriptor.providerLabel,
            modelIdentifier: overrideIdentifier,
            baseURL: descriptor.baseURL,
            apiKey: descriptor.apiKey,
            visionEnabled: descriptor.visionEnabled
        )
    }

    func preparedTranscriptContext(
        transcript: [ProjectedTurn],
        toolConfiguration: AgentToolConfiguration
    ) -> PreparedTranscriptLayout<ProjectedTurn> {
        AgentPromptContextSupport.prepareTranscriptLayout(
            transcript: transcript,
            automaticTranscriptCompactionEnabled: toolConfiguration.automaticTranscriptCompactionEnabled,
            automaticTranscriptRecentTurnLimit: toolConfiguration.automaticTranscriptRecentTurnLimit,
            automaticTranscriptTurnCharacterLimit: toolConfiguration.automaticTranscriptTurnCharacterLimit,
            displayText: { $0.displayText },
            roleDisplayName: { $0.role.displayName },
            rebuild: { turn, truncatedText in
                let part = ProjectedMessagePart(
                    id: turn.id,
                    ordinal: 0,
                    partType: .text,
                    text: truncatedText,
                    blobRef: nil,
                    metadataJSON: nil
                )
                return ProjectedTurn(
                    id: turn.id,
                    role: turn.role,
                    status: turn.status,
                    createdAt: turn.createdAt,
                    contentPreview: truncatedText,
                    parts: [part]
                )
            }
        )
    }

    @MainActor
    func streamFoundationAgentResponse(
        conversationID: UUID,
        assistantTurnID: UUID,
        descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest,
        transcript: [ProjectedTurn],
        generationRunID: UUID,
        shellCommandApprovalStore: ShellCommandApprovalStore
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
#if canImport(FoundationModels)
        let normalizedIdentifier = descriptor.modelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedIdentifier.isEmpty || normalizedIdentifier == "apple.foundation.default" else {
            throw ModelServiceError.unsupportedFoundationModel(normalizedIdentifier)
        }

        let systemModel = SystemLanguageModel.default
        guard case .available = systemModel.availability else {
            throw ModelServiceError.foundationModelUnavailable(
                FoundationModelAvailability.describe(systemModel.availability)
            )
        }

        let bridge = makeAppToolBridge(
            conversationID: conversationID,
            assistantTurnID: assistantTurnID,
            transcript: transcript,
            generationRunID: generationRunID,
            shellCommandApprovalStore: shellCommandApprovalStore
        )
        let toolSuite = FoundationModelsToolSuite(bridge: bridge)
        let session = LanguageModelSession(
            model: systemModel,
            tools: toolSuite.tools,
            instructions: """
            \(request.systemPrompt)

            You may call the available tools multiple times before producing the final answer.
            Use tools whenever the answer depends on the current time or specific conversation context.
            Never emit raw tool-call markup, XML, DSML, or pseudo-function syntax in assistant text.
            Never describe a tool call before making it. Do not output filler such as “let me check tools” or similar preambles.
            If a skill mentions a capability that is not actually available as a declared tool, explain that limitation briefly instead of inventing a tool call.
            Return the final answer directly after tool use is complete.
            """
        )
        let prompt = makeFoundationAgentPrompt(for: request)
        let options = GenerationOptions(temperature: request.temperature)
        let requestPayload = AuditHistoryStore.makeLLMRequestPayload(
            providerLabel: descriptor.providerLabel,
            modelIdentifier: descriptor.modelIdentifier,
            request: request
        )

        return AsyncThrowingStream { continuation in
            let task = Task {
                let auditID = await startAuditLLMCall(
                    providerLabel: descriptor.providerLabel,
                    modelIdentifier: descriptor.modelIdentifier,
                    requestPayload: requestPayload
                )
                do {
                    var previous = ""
                    for try await snapshot in session.streamResponse(to: prompt, options: options) {
                        let content = snapshot.content
                        let delta = String(content.dropFirst(previous.count))
                        previous = content
                        continuation.yield(
                            ModelGenerationChunk(
                                textDelta: delta,
                                accumulatedText: content,
                                reasoningDelta: nil,
                                accumulatedReasoning: nil
                            )
                        )
                    }
                    await completeAuditLLMCall(
                        id: auditID,
                        status: .completed,
                        responsePayload: previous.isEmpty
                            ? nil
                            : AuditHistoryStore.makeLLMResponsePayload(text: previous),
                        errorText: nil
                    )
                    continuation.finish()
                } catch {
                    await completeAuditLLMCall(
                        id: auditID,
                        status: error is CancellationError ? .cancelled : .failed,
                        responsePayload: nil,
                        errorText: error.localizedDescription
                    )
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
#else
        throw ModelServiceError.unsupportedSource(.foundationModels)
#endif
    }

    func makeFoundationAgentPrompt(for request: ModelGenerationRequest) -> String {
        let additionalContext = request.additionalSystemMessages
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.isEmpty == false }
            .joined(separator: "\n\n")
        let transcript = request.transcript
            .suffix(12)
            .map { "\($0.role.displayName): \($0.displayText)" }
            .joined(separator: "\n\n")

        if transcript.isEmpty, additionalContext.isEmpty {
            return request.normalizedInput
        }

        let contextBlock = additionalContext.isEmpty
            ? ""
            : """
            Additional context:

            \(additionalContext)

            """

        return """
        \(contextBlock)Conversation so far:

        \(transcript)

        Latest user message:
        \(request.normalizedInput)
        """
    }

    @MainActor
    func submitUserMessage(
        conversationID: UUID,
        branchID: UUID,
        text: String,
        attachments: [ConversationAttachment] = [],
        shellCommandApprovalStore: ShellCommandApprovalStore,
        onAssistantTextUpdate: (@MainActor @Sendable (UUID, String) async -> Void)? = nil,
        onThinkingUpdate: (@MainActor @Sendable (String?) async -> Void)? = nil
        ) async throws -> SubmissionResult {
        let descriptor = try resolvedConversationProviderDescriptor()
        let useNativeVision = descriptor.visionEnabled
            && (descriptor.source == .openAICompatibleHTTP || descriptor.source == .localModelServer)

        let normalizedUserInput: String
        let visionImageParts: [OpenAIAgentImagePart]
        if useNativeVision {
            let (inputText, imageParts) = await Task.detached(priority: .userInitiated) {
                let text = ConversationAttachment.renderedModelInputTextForVision(
                    message: text,
                    attachments: attachments
                )
                let parts = ConversationAttachment.nativeVisionImageParts(from: attachments)
                return (text, parts)
            }.value
            normalizedUserInput = inputText
            visionImageParts = imageParts
        } else {
            normalizedUserInput = await Task.detached(priority: .userInitiated) {
                AttachmentAutoReadService.renderedModelInputText(
                    message: text,
                    attachments: attachments
                )
            }.value
            visionImageParts = []
        }
        Self.logger.info("engine submit begin conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public) chars=\(normalizedUserInput.count, privacy: .public)")
        let userTurn = try store.appendTurn(
            conversationID: conversationID,
            branchID: branchID,
            role: .user,
            text: text,
            attachments: attachments,
            status: .complete
        )

        let assistantTurn = try store.createAssistantTurn(
            conversationID: conversationID,
            branchID: branchID,
            placeholderText: AppLocalization.thinkingPlaceholderToken
        )
        await onAssistantTextUpdate?(assistantTurn.id, "")
        await onThinkingUpdate?(nil)
        var generationRunID: UUID?

        do {
            let transcript = try projectionService.projectTranscript(
                conversationID: conversationID,
                branchID: branchID,
                headTurnID: userTurn.id
            )
            let route = try await router.route(
                AgentRoutingContext(
                    conversationID: conversationID,
                    branchID: branchID,
                    userInput: normalizedUserInput,
                    transcript: transcript
                )
            )
            let plan = try await planner.plan(for: route, transcript: transcript)
            let toolConfiguration = resolvedToolConfiguration(conversationID: conversationID)
            let skillConfiguration = resolvedSkillConfiguration()
            let transcriptContext = preparedTranscriptContext(
                transcript: transcript,
                toolConfiguration: toolConfiguration
            )
            let contextBlocks = automaticContextBlocks(
                conversationID: conversationID,
                toolConfiguration: toolConfiguration
            ) + transcriptContext.contextBlocks
            Self.logger.debug("engine descriptor conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public) source=\(descriptor.source.rawValue, privacy: .public) model=\(descriptor.modelIdentifier, privacy: .public)")
            let generationRun = try store.startGenerationRun(
                turnID: assistantTurn.id,
                modelProvider: descriptor.providerLabel,
                modelIdentifier: descriptor.modelIdentifier,
                promptVersion: "v1",
                inferenceProfile: (toolConfiguration.hasEnabledTools || skillConfiguration.hasEnabledSkills)
                    ? "agentic-tool-calling"
                    : (route.requiresTools ? "tool-capable" : "default"),
                seed: nil
            )
            generationRunID = generationRun.id
            try store.updateTurnStatus(turnID: assistantTurn.id, status: .generating)
            let request = ModelGenerationRequest(
                normalizedInput: route.normalizedInput,
                systemPrompt: plan.systemPrompt,
                contextBlocks: contextBlocks,
                transcript: transcriptContext.transcript,
                temperature: resolvedNormalResponseTemperature(),
                imageParts: visionImageParts
            )
            let stream: AsyncThrowingStream<ModelGenerationChunk, Error>
            if descriptor.source == .foundationModels, toolConfiguration.hasEnabledTools || skillConfiguration.hasEnabledSkills {
                stream = try streamFoundationAgentResponse(
                    conversationID: conversationID,
                    assistantTurnID: assistantTurn.id,
                    descriptor: descriptor,
                    request: request,
                    transcript: transcript,
                    generationRunID: generationRun.id,
                    shellCommandApprovalStore: shellCommandApprovalStore
                )
            } else if descriptor.source == .onDeviceModels, toolConfiguration.hasEnabledTools || skillConfiguration.hasEnabledSkills {
                stream = try streamAppleLocalAgentResponse(
                    conversationID: conversationID,
                    assistantTurnID: assistantTurn.id,
                    descriptor: descriptor,
                    request: request,
                    transcript: transcript,
                    generationRunID: generationRun.id,
                    shellCommandApprovalStore: shellCommandApprovalStore
                )
            } else if descriptor.source == .localModelServer, toolConfiguration.hasEnabledTools || skillConfiguration.hasEnabledSkills {
                stream = try streamExternalLocalAgentResponse(
                    conversationID: conversationID,
                    assistantTurnID: assistantTurn.id,
                    descriptor: descriptor,
                    request: request,
                    transcript: transcript,
                    generationRunID: generationRun.id,
                    shellCommandApprovalStore: shellCommandApprovalStore
                )
            } else if descriptor.source == .openAICompatibleHTTP, toolConfiguration.hasEnabledTools || skillConfiguration.hasEnabledSkills {
                stream = try streamOpenAICompatibleAgentResponse(
                    conversationID: conversationID,
                    assistantTurnID: assistantTurn.id,
                    descriptor: descriptor,
                    request: request,
                    transcript: transcript,
                    generationRunID: generationRun.id,
                    shellCommandApprovalStore: shellCommandApprovalStore
                )
            } else {
                _ = try await toolExecutor.execute(plan: plan)
                stream = try modelService.streamGenerate(using: descriptor, request: request)
            }
            var accumulatedResponse = ""

            for try await chunk in stream {
                accumulatedResponse = chunk.accumulatedText
                Self.logger.debug("engine chunk conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public) chars=\(chunk.accumulatedText.count, privacy: .public) hasReasoning=\((chunk.accumulatedReasoning?.isEmpty == false), privacy: .public)")
                try store.updateGenerationRunThinkingText(
                    runID: generationRun.id,
                    thinkingText: chunk.accumulatedReasoning
                )
                await onThinkingUpdate?(chunk.accumulatedReasoning)
                let visibleResponse = sanitizedAssistantVisibleText(from: accumulatedResponse)
                let normalizedResponse = visibleResponse.trimmingCharacters(in: .whitespacesAndNewlines)

                if !normalizedResponse.isEmpty {
                    do {
                        try store.replaceTurnContent(
                            turnID: assistantTurn.id,
                            text: visibleResponse,
                            status: .generating
                        )
                    } catch {
                        if isMissingTurnError(error, turnID: assistantTurn.id) {
                            Self.logger.info("engine stream interrupted because assistant turn disappeared conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public) turn=\(assistantTurn.id.uuidString, privacy: .public)")
                            throw CancellationError()
                        }
                        throw error
                    }
                    await onAssistantTextUpdate?(assistantTurn.id, visibleResponse)
                }
            }

            let finalResponse = sanitizedAssistantVisibleText(from: accumulatedResponse)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !finalResponse.isEmpty else {
                throw ModelServiceError.emptyResponse
            }

            let response = ModelGenerationResult(
                text: finalResponse,
                providerLabel: descriptor.providerLabel,
                modelIdentifier: descriptor.modelIdentifier,
                tokenCountInput: request.systemPrompt.split(whereSeparator: \.isWhitespace).count +
                    request.additionalSystemMessages.joined(separator: " ").split(whereSeparator: \.isWhitespace).count +
                    transcript.map(\.displayText).joined(separator: " ").split(whereSeparator: \.isWhitespace).count,
                tokenCountOutput: finalResponse.split(whereSeparator: \.isWhitespace).count
            )

            do {
                try store.replaceTurnContent(
                    turnID: assistantTurn.id,
                    text: response.text,
                    status: .complete
                )
            } catch {
                if isMissingTurnError(error, turnID: assistantTurn.id) {
                    Self.logger.info("engine completion interrupted because assistant turn disappeared conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public) turn=\(assistantTurn.id.uuidString, privacy: .public)")
                    throw CancellationError()
                }
                throw error
            }
            let completedTranscript = try projectionService.projectTranscript(
                conversationID: conversationID,
                branchID: branchID,
                headTurnID: nil
            )
            let summary = try await summarizer.summarizeIfNeeded(
                conversationID: conversationID,
                branchID: branchID,
                transcript: completedTranscript
            )
            try store.completeGenerationRun(
                runID: generationRun.id,
                finishReason: .completed,
                tokenCountInput: response.tokenCountInput ?? text.split(whereSeparator: \.isWhitespace).count,
                tokenCountOutput: response.tokenCountOutput ?? response.text.split(whereSeparator: \.isWhitespace).count
            )

            return SubmissionResult(
                userTurnID: userTurn.id,
                assistantTurnID: assistantTurn.id,
                summary: summary
            )
        } catch {
            Self.logger.error("engine submit failed conversation=\(conversationID.uuidString, privacy: .public) branch=\(branchID.uuidString, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
            await onThinkingUpdate?(nil)
            let finishReason = generationFinishReason(for: error)
            if let generationRunID {
                try? store.completeGenerationRun(
                    runID: generationRunID,
                    finishReason: finishReason,
                    tokenCountInput: text.split(whereSeparator: \.isWhitespace).count,
                    tokenCountOutput: nil
                )
            }
            if isMissingTurnError(error, turnID: assistantTurn.id) == false {
                try? store.replaceTurnContent(
                    turnID: assistantTurn.id,
                    text: assistantFailureText(for: error),
                    status: assistantFailureStatus(for: error)
                )
            }
            throw error
        }
    }

}
