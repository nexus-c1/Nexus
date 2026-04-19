import Foundation
import SwiftData

extension WatchConversationEngine {
    func resolvedSystemPrompt(from settings: ModelServiceSettings) -> String {
        let custom = settings.customSystemPrompt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let assistantName = settings.preferredAssistantName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Nexus"
        let userName = settings.preferredUserName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "User"

        let identity = """
        Assistant name: \(assistantName)
        User name: \(userName)
        """

        let base = custom.isEmpty ? WatchAppLocalization.defaultSystemPrompt : custom
        return "\(base)\n\n\(identity)"
    }

    func generateTitleIfNeeded(
        conversationID: UUID,
        userMessage: String,
        assistantResponse: String,
        settings: ModelServiceSettings,
        descriptor: WatchModelProviderDescriptor
    ) async throws {
        let conversation = try fetchConversation(id: conversationID)
        let currentTitle = conversation.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let truncatedFirst = String(userMessage.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines).prefix(28))
        guard currentTitle == WatchAppLocalization.defaultConversationTitle
                || currentTitle == truncatedFirst else {
            return
        }

        let namingPrompt = (settings.customChatNamingPrompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let systemPrompt = Self.defaultChatNamingPrompt
        let effectivePrompt = namingPrompt.isEmpty ? systemPrompt : namingPrompt

        let input = """
        First user message:
        \(userMessage)

        First assistant reply:
        \(String(assistantResponse.prefix(300)))
        """

        let titleRequest = WatchModelGenerationRequest(
            conversationID: conversationID,
            normalizedInput: input,
            systemPrompt: effectivePrompt,
            contextBlocks: [],
            transcript: [],
            temperature: max(settings.chatTitleTemperature ?? 0.2, 0)
        )

        do {
            let stream = try streamGenerate(using: descriptor, request: titleRequest)
            var generatedTitle = ""
            for try await chunk in stream {
                generatedTitle = chunk.accumulatedText
            }

            let normalized = Self.normalizedGeneratedTitle(generatedTitle)
            guard Self.isValidGeneratedTitle(normalized) else {
                return
            }

            conversation.title = normalized
            conversation.updatedAt = .now
            try modelContext.save()
        } catch {
            // Title generation is best-effort; don't propagate failures.
        }
    }

    static let defaultChatNamingPrompt = """
    You generate concise chat titles for a conversation list.
    Your task is to name the user's topic, not describe yourself.
    Return exactly one short title line and nothing else.
    Rules:
    - 2 to 6 words.
    - specific to the user's topic.
    - no quotes, markdown, bullets, prefixes, or explanations.
    - never mention capabilities, assistant behavior, summaries, or generic chat labels.
    - never answer the user's question.
    """

    static func normalizedGeneratedTitle(_ rawTitle: String) -> String {
        let trimmed = rawTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let firstLine = trimmed
            .split(separator: "\n", omittingEmptySubsequences: true)
            .first
            .map(String.init) ?? trimmed
        let withoutPrefix: String
        if firstLine.lowercased().hasPrefix("title:") {
            withoutPrefix = String(firstLine.dropFirst("title:".count))
        } else {
            withoutPrefix = firstLine
        }
        let stripped = withoutPrefix.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        let collapsed = stripped
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return String(collapsed.prefix(60))
            .trimmingCharacters(in: CharacterSet(charactersIn: " .,:;!?-"))
    }

    static func isValidGeneratedTitle(_ title: String) -> Bool {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.isEmpty == false,
              normalized != WatchAppLocalization.defaultConversationTitle else {
            return false
        }
        let lowercased = normalized.lowercased()
        let banned = ["my capabilities", "summary of", "our conversation", "here is", "i can help", "assistant", "capabilities"]
        if banned.contains(where: { lowercased.contains($0) }) {
            return false
        }
        if normalized.contains(":") || normalized.contains("\n") {
            return false
        }
        let wordCount = normalized.split(whereSeparator: \.isWhitespace).count
        return (1...8).contains(wordCount)
    }
}
