import Foundation
import OSLog

extension LocalConversationEngine {
    func streamOpenAIFinalAnswer(
        endpoint: URL,
        apiKey: String?,
        providerLabel: String,
        modelIdentifier: String,
        messages: [OpenAIAgentMessage],
        temperature: Double,
        initialAccumulatedReasoning: String,
        continuation: AsyncThrowingStream<ModelGenerationChunk, Error>.Continuation
    ) async throws {
        for attempt in 0..<2 {
            var finalMessages = messages
            if attempt > 0 {
                finalMessages.append(
                    OpenAIAgentMessage(
                        role: "user",
                        content: finalAnswerNoToolsReminderMessage(),
                        toolCalls: nil,
                        toolCallID: nil
                    )
                )
            }
            let payload = OpenAIAgentChatRequest(
                model: modelIdentifier,
                messages: finalMessages,
                temperature: temperature,
                maxTokens: 1200,
                stream: true,
                tools: nil,
                toolChoice: nil
            )

            var urlRequest = URLRequest(url: endpoint)
            urlRequest.httpMethod = "POST"
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let apiKey, apiKey.isEmpty == false {
                urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            let requestBody = try JSONEncoder().encode(payload)
            urlRequest.httpBody = requestBody
            let auditID = await startAuditLLMCall(
                providerLabel: providerLabel,
                modelIdentifier: modelIdentifier,
                requestPayload: AuditHistoryStore.prettyJSONString(from: requestBody) ?? "<empty>"
            )

            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: urlRequest)
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw ModelServiceError.invalidHTTPResponse
                }
                guard (200..<300).contains(httpResponse.statusCode) else {
                    var preview = ""
                    for try await line in bytes.lines.prefix(6) {
                        preview += line
                    }
                    throw ModelServiceError.httpFailure(httpResponse.statusCode, preview)
                }

                var accumulated = ""
                var accumulatedReasoning = initialAccumulatedReasoning
                var emittedVisibleText = ""
                for try await rawLine in bytes.lines {
                    let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard line.hasPrefix("data:") else {
                        continue
                    }

                    let payloadLine = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
                    if payloadLine == "[DONE]" {
                        break
                    }

                    guard let data = payloadLine.data(using: .utf8) else {
                        continue
                    }

                    let responsePayload = try JSONDecoder().decode(OpenAIAgentStreamResponse.self, from: data)
                    let delta = responsePayload.choices
                        .compactMap { $0.delta?.content }
                        .joined()
                    let reasoningDelta = responsePayload.choices
                        .compactMap { $0.delta?.reasoningContent }
                        .joined()

                    if !reasoningDelta.isEmpty {
                        accumulatedReasoning += reasoningDelta
                    }

                    guard !delta.isEmpty || !reasoningDelta.isEmpty else {
                        continue
                    }

                    accumulated += delta
                    if let semanticState = try? classifyAssistantStreamContent(
                        rawContent: accumulated,
                        reasoningText: accumulatedReasoning
                    ) {
                        let visibleText = semanticState.visibleText
                        if visibleText.count > emittedVisibleText.count {
                            let deltaStart = visibleText.index(visibleText.startIndex, offsetBy: emittedVisibleText.count)
                            let nextDelta = String(visibleText[deltaStart...])
                            if nextDelta.isEmpty == false {
                                emittedVisibleText = visibleText
                                continuation.yield(
                                    ModelGenerationChunk(
                                        textDelta: nextDelta,
                                        accumulatedText: visibleText,
                                        reasoningDelta: nil,
                                        accumulatedReasoning: accumulatedReasoning.isEmpty ? nil : accumulatedReasoning
                                    )
                                )
                            }
                        }
                    }
                    if !reasoningDelta.isEmpty {
                        continuation.yield(
                            ModelGenerationChunk(
                                textDelta: "",
                                accumulatedText: emittedVisibleText,
                                reasoningDelta: reasoningDelta,
                                accumulatedReasoning: accumulatedReasoning.isEmpty ? nil : accumulatedReasoning
                            )
                        )
                    }
                }

                let semanticState = try classifyAssistantStreamContent(
                    rawContent: accumulated,
                    reasoningText: accumulatedReasoning
                )
                switch semanticState.classification {
                case .rawToolCall(let toolInvocation):
                    if !semanticState.visibleText.isEmpty {
                        Self.logger.warning("openai final answer recovered after leaked raw tool call model=\(modelIdentifier, privacy: .public) tool=\(toolInvocation.name, privacy: .public)")
                    } else if attempt == 0 {
                        Self.logger.warning("openai final answer retry after leaked raw tool call model=\(modelIdentifier, privacy: .public) tool=\(toolInvocation.name, privacy: .public)")
                        continue
                    } else {
                        throw ModelServiceError.httpFailure(
                            0,
                            "Provider ignored the stop-using-tools instruction during final answer streaming and returned a raw tool call: \(toolInvocation.name)"
                        )
                    }
                case .reasoningOnly, .empty:
                    throw ModelServiceError.emptyResponse
                case .structuredToolCalls:
                    throw ModelServiceError.httpFailure(0, "Structured tool calls are unsupported in the final answer stream.")
                case .finalAnswer:
                    break
                }
                if semanticState.visibleText.count > emittedVisibleText.count {
                    let deltaStart = semanticState.visibleText.index(semanticState.visibleText.startIndex, offsetBy: emittedVisibleText.count)
                    let trailingDelta = String(semanticState.visibleText[deltaStart...])
                    if trailingDelta.isEmpty == false {
                        continuation.yield(
                            ModelGenerationChunk(
                                textDelta: trailingDelta,
                                accumulatedText: semanticState.visibleText,
                                reasoningDelta: nil,
                                accumulatedReasoning: semanticState.reasoningText.isEmpty ? nil : semanticState.reasoningText
                            )
                        )
                    }
                }
                await completeAuditLLMCall(
                    id: auditID,
                    status: .completed,
                    responsePayload: AuditHistoryStore.makeLLMResponsePayload(text: semanticState.visibleText),
                    errorText: nil
                )
                continuation.finish()
                return
            } catch {
                await completeAuditLLMCall(
                    id: auditID,
                    status: error is CancellationError ? .cancelled : .failed,
                    responsePayload: nil,
                    errorText: error.localizedDescription
                )
                if attempt == 0,
                   case ModelServiceError.emptyResponse = error {
                    Self.logger.warning("openai final answer retry after empty response model=\(modelIdentifier, privacy: .public)")
                    continue
                }
                throw error
            }
        }
    }
}
