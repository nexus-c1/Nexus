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

extension LocalConversationEngine {
    func streamExternalLocalAgentResponse(
        conversationID: UUID,
        assistantTurnID: UUID,
        descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest,
        transcript: [ProjectedTurn],
        generationRunID: UUID,
        shellCommandApprovalStore: ShellCommandApprovalStore
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        let bridge = makeAppToolBridge(
            conversationID: conversationID,
            assistantTurnID: assistantTurnID,
            transcript: transcript,
            generationRunID: generationRunID,
            shellCommandApprovalStore: shellCommandApprovalStore
        )
        let toolManifest = appleLocalAgentToolManifest(bridge: bridge)
        let toolCallLimit = bridge.toolConfiguration.toolCallLimit
        let planningPrompt = makeAppleLocalAgentPlanningPrompt(
            baseSystemPrompt: request.systemPrompt,
            toolManifest: toolManifest
        )
        let finalPrompt = makeAppleLocalAgentFinalPrompt(
            baseSystemPrompt: request.systemPrompt,
            toolManifest: toolManifest
        )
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
                    var workingTranscript = transcript
                    var usedTools = false
                    var accumulatedResponse = ""
                    var totalToolCalls = 0
                    var forcedFinalAnswer = false

                    while true {
                        if totalToolCalls >= toolCallLimit, forcedFinalAnswer == false {
                            forcedFinalAnswer = true
                            Self.logger.warning("external local agent hit soft tool limit conversation=\(conversationID.uuidString, privacy: .public) run=\(generationRunID.uuidString, privacy: .public) limit=\(toolCallLimit, privacy: .public)")
                            workingTranscript.append(
                                ProjectedTurn(
                                    id: UUID(),
                                    role: .user,
                                    status: .complete,
                                    createdAt: Date(),
                                    contentPreview: toolBudgetStopMessage(limit: toolCallLimit),
                                    parts: [
                                        ProjectedMessagePart(
                                            id: UUID(),
                                            ordinal: 0,
                                            partType: .text,
                                            text: toolBudgetStopMessage(limit: toolCallLimit),
                                            blobRef: nil,
                                            metadataJSON: nil
                                        )
                                    ]
                                )
                            )
                        }
                        let currentPrompt = forcedFinalAnswer ? finalPrompt : planningPrompt
                        let planningRequest = ModelGenerationRequest(
                            normalizedInput: request.normalizedInput,
                            systemPrompt: currentPrompt,
                            contextBlocks: request.contextBlocks,
                            transcript: workingTranscript,
                            temperature: request.temperature
                        )
                        let responseText = try await collectLocalModelServerResponse(
                            executableHint: descriptor.baseURL,
                            modelIdentifier: descriptor.modelIdentifier,
                            request: planningRequest
                        )
                        let normalizedResponse = responseText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard normalizedResponse.isEmpty == false else {
                            throw ModelServiceError.emptyResponse
                        }

                        let semanticState = try classifyPlainAssistantResponse(normalizedResponse)
                        if case .rawToolCall(let toolInvocation) = semanticState.classification {
                            usedTools = true
                            totalToolCalls += 1
                            let toolOutput = try await executeToolCall(
                                named: toolInvocation.name,
                                arguments: toolInvocation.arguments,
                                bridge: bridge
                            )
                            workingTranscript.append(
                                ProjectedTurn(
                                    id: UUID(),
                                    role: .assistant,
                                    status: .complete,
                                    createdAt: Date(),
                                    contentPreview: "Tool request: \(toolInvocation.name)",
                                    parts: [
                                        ProjectedMessagePart(
                                            id: UUID(),
                                            ordinal: 0,
                                            partType: .toolTrace,
                                            text: "Tool request: \(toolInvocation.name)\nArguments: \(toolInvocation.argumentsJSON)",
                                            blobRef: nil,
                                            metadataJSON: nil
                                        )
                                    ]
                                )
                            )
                            workingTranscript.append(
                                ProjectedTurn(
                                    id: UUID(),
                                    role: .tool,
                                    status: .complete,
                                    createdAt: Date(),
                                    contentPreview: toolOutput,
                                    parts: [
                                        ProjectedMessagePart(
                                            id: UUID(),
                                            ordinal: 0,
                                            partType: .toolTrace,
                                            text: "Tool: \(toolInvocation.name)\n\(toolOutput)",
                                            blobRef: nil,
                                            metadataJSON: nil
                                        )
                                    ]
                                )
                            )
                            continue
                        }

                        let visibleResponse = semanticState.visibleText
                        guard visibleResponse.isEmpty == false else {
                            throw ModelServiceError.emptyResponse
                        }

                        if forcedFinalAnswer {
                            accumulatedResponse = visibleResponse
                            continuation.yield(
                                ModelGenerationChunk(
                                    textDelta: visibleResponse,
                                    accumulatedText: visibleResponse,
                                    reasoningDelta: nil,
                                    accumulatedReasoning: nil
                                )
                            )
                            await completeAuditLLMCall(
                                id: auditID,
                                status: .completed,
                                responsePayload: AuditHistoryStore.makeLLMResponsePayload(text: visibleResponse),
                                errorText: nil
                            )
                            continuation.finish()
                            return
                        }

                        if usedTools == false {
                            accumulatedResponse = visibleResponse
                            continuation.yield(
                                ModelGenerationChunk(
                                    textDelta: visibleResponse,
                                    accumulatedText: visibleResponse,
                                    reasoningDelta: nil,
                                    accumulatedReasoning: nil
                                )
                            )
                            await completeAuditLLMCall(
                                id: auditID,
                                status: .completed,
                                responsePayload: AuditHistoryStore.makeLLMResponsePayload(text: visibleResponse),
                                errorText: nil
                            )
                            continuation.finish()
                            return
                        }

                        break
                    }

                    let finalRequest = ModelGenerationRequest(
                        normalizedInput: request.normalizedInput,
                        systemPrompt: finalPrompt,
                        contextBlocks: request.contextBlocks,
                        transcript: workingTranscript,
                        temperature: request.temperature
                    )
                    let finalStream = try await LocalModelServerService.shared.streamChat(
                        executableHint: descriptor.baseURL,
                        modelIdentifier: descriptor.modelIdentifier,
                        request: finalRequest
                    )
                    for try await chunk in finalStream {
                        accumulatedResponse = chunk.accumulatedText
                        continuation.yield(chunk)
                    }
                    await completeAuditLLMCall(
                        id: auditID,
                        status: .completed,
                        responsePayload: accumulatedResponse.isEmpty
                            ? nil
                            : AuditHistoryStore.makeLLMResponsePayload(text: accumulatedResponse),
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
    }

    @MainActor
    func streamOpenAICompatibleAgentResponse(
        conversationID: UUID,
        assistantTurnID: UUID,
        descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest,
        transcript: [ProjectedTurn],
        generationRunID: UUID,
        shellCommandApprovalStore: ShellCommandApprovalStore
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        let baseURL = (descriptor.baseURL ?? "https://api.openai.com/v1/").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let endpoint = AgentOpenAIEndpointResolver.chatCompletionsURL(baseURL: baseURL) else {
            throw ModelServiceError.invalidBaseURL(baseURL)
        }

        let bridge = makeAppToolBridge(
            conversationID: conversationID,
            assistantTurnID: assistantTurnID,
            transcript: transcript,
            generationRunID: generationRunID,
            shellCommandApprovalStore: shellCommandApprovalStore
        )
        let initialMessages = makeOpenAIAgentMessages(for: request)
        let tools = openAIToolDefinitions(
            bridge: bridge
        )
        let toolCallLimit = bridge.toolConfiguration.toolCallLimit

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var messages = initialMessages
                    var usedTools = false
                    var accumulatedReasoning = ""
                    var totalToolCalls = 0
                    var forcedFinalAnswer = false
                    var iteration = 0
                    while true {
                        if totalToolCalls >= toolCallLimit, forcedFinalAnswer == false {
                            forcedFinalAnswer = true
                            messages.append(
                                OpenAIAgentMessage(
                                    role: "user",
                                    content: toolBudgetStopMessage(limit: toolCallLimit),
                                    toolCalls: nil,
                                    toolCallID: nil
                                )
                            )
                        }
                        Self.logger.debug("openai agent iteration conversation=\(conversationID.uuidString, privacy: .public) run=\(generationRunID.uuidString, privacy: .public) step=\(iteration, privacy: .public) usedTools=\(usedTools, privacy: .public)")
                        let message: OpenAIAgentResponseMessage
                        do {
                            var decodedMessage: OpenAIAgentResponseMessage?
                            for responseAttempt in 0..<2 {
                                let payload = OpenAIAgentChatRequest(
                                    model: descriptor.modelIdentifier,
                                    messages: messages,
                                    temperature: request.temperature,
                                    maxTokens: 1200,
                                    stream: false,
                                    tools: forcedFinalAnswer ? nil : tools,
                                    toolChoice: forcedFinalAnswer ? nil : "auto"
                                )

                                var urlRequest = URLRequest(url: endpoint)
                                urlRequest.httpMethod = "POST"
                                urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
                                if let apiKey = descriptor.apiKey, apiKey.isEmpty == false {
                                    urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
                                }
                                let requestBody = try JSONEncoder().encode(payload)
                                urlRequest.httpBody = requestBody
                                let auditID = await startAuditLLMCall(
                                    providerLabel: descriptor.providerLabel,
                                    modelIdentifier: descriptor.modelIdentifier,
                                    requestPayload: AuditHistoryStore.prettyJSONString(from: requestBody) ?? "<empty>"
                                )

                                do {
                                    let (data, response) = try await URLSession.shared.data(for: urlRequest)
                                    guard let httpResponse = response as? HTTPURLResponse else {
                                        throw ModelServiceError.invalidHTTPResponse
                                    }
                                    guard (200..<300).contains(httpResponse.statusCode) else {
                                        let preview = String(decoding: data.prefix(400), as: UTF8.self)
                                        throw ModelServiceError.httpFailure(httpResponse.statusCode, preview)
                                    }

                                    let decoded = try JSONDecoder().decode(OpenAIAgentChatResponse.self, from: data)
                                    guard let candidate = decoded.choices.first?.message else {
                                        throw ModelServiceError.emptyResponse
                                    }
                                    await completeAuditLLMCall(
                                        id: auditID,
                                        status: .completed,
                                        responsePayload: String(decoding: data, as: UTF8.self),
                                        errorText: nil
                                    )
                                    if responseAttempt == 0, isOpenAIResponseMessageEmpty(candidate) {
                                        Self.logger.warning("openai agent retry after empty intermediate response model=\(descriptor.modelIdentifier, privacy: .public)")
                                        continue
                                    }
                                    decodedMessage = candidate
                                    break
                                } catch {
                                    await completeAuditLLMCall(
                                        id: auditID,
                                        status: error is CancellationError ? .cancelled : .failed,
                                        responsePayload: nil,
                                        errorText: error.localizedDescription
                                    )
                                    throw error
                                }
                            }
                            guard let decodedMessage else {
                                throw ModelServiceError.emptyResponse
                            }
                            message = decodedMessage
                        } catch {
                            throw error
                        }

                        let semanticState = try classifyOpenAIResponseMessage(message)
                        if !semanticState.reasoningText.isEmpty {
                            accumulatedReasoning += semanticState.reasoningText
                        }

                        switch semanticState.classification {
                        case .structuredToolCalls(let toolCalls):
                            usedTools = true
                            totalToolCalls += toolCalls.count
                            Self.logger.debug("openai agent tool request conversation=\(conversationID.uuidString, privacy: .public) run=\(generationRunID.uuidString, privacy: .public) step=\(iteration, privacy: .public) count=\(toolCalls.count, privacy: .public)")
                            if !semanticState.reasoningText.isEmpty {
                                continuation.yield(
                                    ModelGenerationChunk(
                                        textDelta: "",
                                        accumulatedText: "",
                                        reasoningDelta: semanticState.reasoningText,
                                        accumulatedReasoning: accumulatedReasoning
                                    )
                                )
                            }
                            messages.append(
                                OpenAIAgentMessage(
                                    role: "assistant",
                                    content: semanticState.visibleText,
                                    toolCalls: toolCalls,
                                    toolCallID: nil
                                )
                            )

                            for toolCall in toolCalls {
                                Self.logger.debug("openai agent execute tool conversation=\(conversationID.uuidString, privacy: .public) run=\(generationRunID.uuidString, privacy: .public) step=\(iteration, privacy: .public) tool=\(toolCall.function.name, privacy: .public) type=\(toolCall.type, privacy: .public)")
                                let toolOutput = try await executeOpenAIToolCall(toolCall, bridge: bridge)
                                Self.logger.debug("openai agent tool completed conversation=\(conversationID.uuidString, privacy: .public) run=\(generationRunID.uuidString, privacy: .public) step=\(iteration, privacy: .public) tool=\(toolCall.function.name, privacy: .public) chars=\(toolOutput.count, privacy: .public)")
                                messages.append(
                                    OpenAIAgentMessage(
                                        role: "tool",
                                        content: toolOutput,
                                        toolCalls: nil,
                                        toolCallID: toolCall.id
                                    )
                                )
                            }
                            iteration += 1
                            continue
                        case .rawToolCall(let toolInvocation):
                            usedTools = true
                            totalToolCalls += 1
                            Self.logger.debug("openai agent fallback tool request conversation=\(conversationID.uuidString, privacy: .public) run=\(generationRunID.uuidString, privacy: .public) step=\(iteration, privacy: .public) tool=\(toolInvocation.name, privacy: .public)")
                            if !semanticState.reasoningText.isEmpty {
                                continuation.yield(
                                    ModelGenerationChunk(
                                        textDelta: "",
                                        accumulatedText: "",
                                        reasoningDelta: semanticState.reasoningText,
                                        accumulatedReasoning: accumulatedReasoning.isEmpty ? nil : accumulatedReasoning
                                    )
                                )
                            }
                            if !semanticState.visibleText.isEmpty {
                                messages.append(
                                    OpenAIAgentMessage(
                                        role: "assistant",
                                        content: semanticState.visibleText,
                                        toolCalls: nil,
                                        toolCallID: nil
                                    )
                                )
                            }
                            let toolOutput = try await executeToolCall(
                                named: toolInvocation.name,
                                arguments: toolInvocation.arguments,
                                bridge: bridge
                            )
                            messages.append(
                                OpenAIAgentMessage(
                                    role: "tool",
                                    content: toolOutput,
                                    toolCalls: nil,
                                    toolCallID: nil
                                )
                            )
                            iteration += 1
                            continue
                        case .finalAnswer:
                            continuation.yield(
                                ModelGenerationChunk(
                                    textDelta: semanticState.visibleText,
                                    accumulatedText: semanticState.visibleText,
                                    reasoningDelta: semanticState.reasoningText.isEmpty ? nil : semanticState.reasoningText,
                                    accumulatedReasoning: accumulatedReasoning.isEmpty ? nil : accumulatedReasoning
                                )
                            )
                            continuation.finish()
                            return
                        case .reasoningOnly, .empty:
                            if usedTools {
                                try await streamOpenAIFinalAnswer(
                                    endpoint: endpoint,
                                    apiKey: descriptor.apiKey,
                                    providerLabel: descriptor.providerLabel,
                                    modelIdentifier: descriptor.modelIdentifier,
                                    messages: messages,
                                    temperature: request.temperature,
                                    initialAccumulatedReasoning: accumulatedReasoning,
                                    continuation: continuation
                                )
                                return
                            }
                            throw ModelServiceError.emptyResponse
                        }
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

}
