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
    func streamAppleLocalAgentResponse(
        conversationID: UUID,
        assistantTurnID: UUID,
        descriptor: ModelProviderDescriptor,
        request: ModelGenerationRequest,
        transcript: [ProjectedTurn],
        generationRunID: UUID,
        shellCommandApprovalStore: ShellCommandApprovalStore
    ) throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        guard let modelFilePath = descriptor.baseURL,
              modelFilePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw ModelServiceError.missingLocalModelFile(descriptor.modelIdentifier)
        }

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
                            Self.logger.warning("apple local agent hit soft tool limit conversation=\(conversationID.uuidString, privacy: .public) run=\(generationRunID.uuidString, privacy: .public) limit=\(toolCallLimit, privacy: .public)")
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
                        let responseText = try await collectOnDeviceModelsResponse(
                            modelIdentifier: descriptor.modelIdentifier,
                            modelFilePath: modelFilePath,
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
                    let finalStream = try await OnDeviceModelService.shared.streamChat(
                        modelIdentifier: descriptor.modelIdentifier,
                        modelFilePath: modelFilePath,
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

    func collectOnDeviceModelsResponse(
        modelIdentifier: String,
        modelFilePath: String,
        request: ModelGenerationRequest
    ) async throws -> String {
        let stream = try await OnDeviceModelService.shared.streamChat(
            modelIdentifier: modelIdentifier,
            modelFilePath: modelFilePath,
            request: request
        )
        var accumulated = ""
        for try await chunk in stream {
            accumulated = chunk.accumulatedText
        }
        return accumulated
    }

    func collectLocalModelServerResponse(
        executableHint: String?,
        modelIdentifier: String,
        request: ModelGenerationRequest
    ) async throws -> String {
        let stream = try await LocalModelServerService.shared.streamChat(
            executableHint: executableHint,
            modelIdentifier: modelIdentifier,
            request: request
        )
        var accumulated = ""
        for try await chunk in stream {
            accumulated = chunk.accumulatedText
        }
        return accumulated
    }

}
