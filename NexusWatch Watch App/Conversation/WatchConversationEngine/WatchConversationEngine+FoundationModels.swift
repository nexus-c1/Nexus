import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

extension WatchConversationEngine {
    func streamWithFoundationModels(
        using descriptor: WatchModelProviderDescriptor,
        request: WatchModelGenerationRequest
    ) throws -> AsyncThrowingStream<WatchModelGenerationChunk, Error> {
        #if canImport(FoundationModels)
        let normalizedIdentifier = descriptor.modelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedIdentifier.isEmpty || normalizedIdentifier == "apple.foundation.default" else {
            throw WatchConversationDataError.unsupportedSource(.foundationModels)
        }

        let systemModel = SystemLanguageModel.default
        guard case .available = systemModel.availability else {
            throw WatchConversationDataError.unsupportedSource(.foundationModels)
        }

        let instructions = request.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let session = instructions.isEmpty
            ? LanguageModelSession(model: systemModel)
            : LanguageModelSession(model: systemModel, instructions: instructions)
        let prompt = foundationPrompt(for: request)
        let options = GenerationOptions(temperature: request.temperature)

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var previous = ""
                    for try await snapshot in session.streamResponse(to: prompt, options: options) {
                        let content = snapshot.content
                        let delta = String(content.dropFirst(previous.count))
                        previous = content
                        guard delta.isEmpty == false else {
                            continue
                        }
                        continuation.yield(
                            WatchModelGenerationChunk(
                                textDelta: delta,
                                accumulatedText: content
                            )
                        )
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
        #else
        throw WatchConversationDataError.unsupportedSource(.foundationModels)
        #endif
    }

    func foundationPrompt(for request: WatchModelGenerationRequest) -> String {
        let additionalContext = request.additionalSystemMessages
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.isEmpty == false }
            .joined(separator: "\n\n")
        let transcript = request.transcript
            .suffix(12)
            .map { "\($0.role.rawValue.capitalized): \($0.displayText)" }
            .joined(separator: "\n\n")

        let contextBlock = additionalContext.isEmpty ? "" : "Additional context:\n\n\(additionalContext)\n\n"
        if transcript.isEmpty {
            return """
            \(contextBlock)\(request.normalizedInput)
            """
        }
        return """
        \(contextBlock)Conversation so far:

        \(transcript)

        Reply to the latest user message:
        \(request.normalizedInput)
        """
    }
}
