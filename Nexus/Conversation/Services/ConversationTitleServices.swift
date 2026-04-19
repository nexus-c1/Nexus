import Foundation
import SwiftData

@MainActor
struct ConversationTitleService {
    let modelContext: ModelContext
    private static let maxFallbackCJKTitleLength = 18
    private static let maxFallbackWordCount = 5

    static let defaultChatNamingPrompt = """
    You generate concise chat titles for a conversation list.
    Your task is to name the user's topic, not describe yourself.
    Use the same language as the user's message.
    Return exactly one short title line and nothing else.
    Rules:
    - 2 to 6 words.
    - specific to the user's concrete topic, goal, or bug symptom.
    - no quotes, markdown, bullets, prefixes, or explanations.
    - never mention capabilities, assistant behavior, summaries, or generic chat labels.
    - if the user is fixing or analyzing something, title the specific problem, not the subsystem name alone.
    - never answer the user's question.

    Good examples:
    - Family Camping Checklist
    - Debugging SwiftData Migration
    - Trip Budget Planning

    Bad examples:
    - My Capabilities
    - Here is a concise title
    - Summary of Our Conversation
    - Chat Title Generation
    - Conversation Naming
    """

    enum RenameSource {
        case manual
        case tool
    }

    func renameConversation(
        _ conversation: Conversation,
        to proposedTitle: String,
        source: RenameSource = .manual
    ) throws {
        let normalizedTitle = normalizedTitle(from: proposedTitle)
        guard normalizedTitle.isEmpty == false else {
            return
        }

        let settings = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()

        conversation.title = normalizedTitle
        if source == .tool, settings.resetAutoRenameCountOnToolRename == true {
            conversation.autoRenameTurnCount = 0
        }
        conversation.updatedAt = .now
        try modelContext.save()
    }

    func generateTitleFromFirstMessage(_ message: String) async throws -> String {
        try await generateTitle(
            input: """
            First user message:
            \(message)
            """,
            fallbackSource: message
        )
    }

    func generateTitleFromFirstExchange(question: String, answer: String) async throws -> String {
        try await generateTitle(
            input: """
            First user message:
            \(question)

            First assistant reply:
            \(answer)
            """,
            fallbackSource: question
        )
    }

    func generateReviewTitle(from transcript: [ProjectedTurn]) async throws -> String {
        let transcriptText = transcript
            .map { "\($0.role.displayName): \($0.displayText)" }
            .joined(separator: "\n\n")
        let fallbackSource = transcript
            .reversed()
            .first(where: {
                $0.role == .user &&
                $0.displayTextExcludingAttachments.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            })?
            .displayTextExcludingAttachments ?? transcript.last?.displayTextExcludingAttachments ?? ""

        return try await generateTitle(
            input: """
            Full conversation transcript:
            \(transcriptText)
            """,
            fallbackSource: fallbackSource
        )
    }

    private func generateTitle(input: String, fallbackSource: String) async throws -> String {
        let settings = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        let modelService = UniversalAIModelService(modelContext: modelContext)
        let activeDescriptor = try modelService.activeProviderDescriptor()
        let overrideModelIdentifier = settings.chatNamingModelIdentifier?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let descriptor = overrideModelIdentifier.isEmpty
            ? activeDescriptor
            : ModelProviderDescriptor(
                source: activeDescriptor.source,
                providerLabel: activeDescriptor.providerLabel,
                modelIdentifier: overrideModelIdentifier,
                baseURL: activeDescriptor.baseURL,
                apiKey: activeDescriptor.apiKey,
                visionEnabled: activeDescriptor.visionEnabled
            )

        let systemPrompt = resolvedChatNamingPrompt(from: settings)
        let candidate = try await generateCandidateTitle(
            using: modelService,
            descriptor: descriptor,
            input: input,
            systemPrompt: systemPrompt,
            temperature: max(settings.chatTitleTemperature ?? 0.3, 0)
        )
        if isValidGeneratedTitle(candidate, source: fallbackSource) {
            return candidate
        }

        let strictCandidate = try await generateCandidateTitle(
            using: modelService,
            descriptor: descriptor,
            input: input,
            systemPrompt: strictChatNamingPrompt(from: systemPrompt),
            temperature: max(settings.chatTitleTemperature ?? 0.3, 0)
        )
        if isValidGeneratedTitle(strictCandidate, source: fallbackSource) {
            return strictCandidate
        }

        return fallbackTitle(from: fallbackSource)
    }

    private func generateCandidateTitle(
        using modelService: UniversalAIModelService,
        descriptor: ModelProviderDescriptor,
        input: String,
        systemPrompt: String,
        temperature: Double
    ) async throws -> String {
        let response = try await modelService.generate(
            using: descriptor,
            request: ModelGenerationRequest(
                normalizedInput: input,
                systemPrompt: systemPrompt,
                transcript: [],
                temperature: temperature
            )
        )
        return normalizedTitle(from: response.text)
    }

    private func resolvedChatNamingPrompt(from settings: ModelServiceSettings) -> String {
        let prompt = (settings.customChatNamingPrompt ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return prompt.isEmpty ? Self.defaultChatNamingPrompt : prompt
    }

    private func strictChatNamingPrompt(from basePrompt: String) -> String {
        """
        \(basePrompt)

        Additional validation for this retry:
        - reject vague titles like Chat Title Generation, Conversation Naming, Analysis Request, Bug Help, or Image Question.
        - include at least one concrete keyword from the user's topic.
        - if the topic is a bug or regression, mention the symptom or affected feature.
        """
    }

    private func normalizedTitle(from rawTitle: String) -> String {
        let trimmed = rawTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")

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

        let strippedQuotes = withoutPrefix.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’ "))
        let collapsedWhitespace = strippedQuotes
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        let truncated = String(collapsedWhitespace.prefix(80))
            .trimmingCharacters(in: CharacterSet(charactersIn: " .,:;!?-"))

        return truncated.isEmpty ? AppLocalization.defaultConversationTitle : truncated
    }

    private func isValidGeneratedTitle(_ title: String, source: String) -> Bool {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.isEmpty == false,
              normalized != AppLocalization.defaultConversationTitle else {
            return false
        }

        let lowercased = normalized.lowercased()
        let bannedPhrases = [
            "my capabilities",
            "what i do best",
            "triangle principle",
            "summary of",
            "our conversation",
            "here is",
            "i can help",
            "assistant",
            "capabilities",
            "chat title",
            "title generation",
            "conversation naming",
            "analysis request",
        ]
        if bannedPhrases.contains(where: { lowercased.contains($0) }) {
            return false
        }

        if normalized.contains(":") || normalized.contains("\n") {
            return false
        }

        if Self.containsCJK(normalized) {
            guard (2...Self.maxFallbackCJKTitleLength).contains(normalized.count) else {
                return false
            }

            let bannedExactTitles: Set<String> = [
                "聊天标题生成",
                "对话标题生成",
                "会话标题生成",
                "聊天命名",
                "对话命名",
                "标题生成",
                "独立对话",
                "新对话",
            ]
            return bannedExactTitles.contains(normalized) == false
        }

        let titleTokens = normalized
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.isEmpty == false }
            .map { $0.lowercased() }
        let wordCount = titleTokens.count
        guard (2...8).contains(wordCount) else {
            return false
        }

        let genericWords: Set<String> = [
            "analysis", "assistant", "bug", "chat", "conversation", "debugging", "generation",
            "help", "issue", "message", "naming", "problem", "question", "reply", "request",
            "summary", "system", "title", "titles", "topic"
        ]
        let meaningfulTitleTokens = titleTokens.filter { genericWords.contains($0) == false }
        guard meaningfulTitleTokens.isEmpty == false else {
            return false
        }

        let sourceKeywords = sourceMeaningfulKeywords(from: source)
        if sourceKeywords.isEmpty == false && meaningfulTitleTokens.contains(where: { sourceKeywords.contains($0) }) == false {
            return false
        }

        return true
    }

    private func fallbackTitle(from source: String) -> String {
        let cleaned = source
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard cleaned.isEmpty == false else {
            return AppLocalization.defaultConversationTitle
        }

        if Self.containsCJK(cleaned) {
            return Self.compactCJKTitleFragment(from: cleaned)
        }

        let selectedWords = Array(sourceMeaningfulKeywords(from: cleaned).prefix(Self.maxFallbackWordCount))
        guard selectedWords.isEmpty == false else {
            return String(cleaned.prefix(48)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return selectedWords
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    private static func compactCJKTitleFragment(from text: String) -> String {
        let segments = text
            .components(separatedBy: CharacterSet(charactersIn: "，。！？；：,.!?;:\n\r"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.isEmpty == false }

        guard let candidate = segments.first else {
            return String(text.prefix(maxFallbackCJKTitleLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if candidate.count <= maxFallbackCJKTitleLength {
            return candidate
        }

        let prefix = String(candidate.prefix(maxFallbackCJKTitleLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        return prefix.isEmpty ? String(candidate.suffix(maxFallbackCJKTitleLength)) : prefix
    }

    private static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
        }
    }

    private func sourceMeaningfulKeywords(from text: String) -> [String] {
        let stopWords: Set<String> = [
            "a", "an", "and", "are", "at", "be", "can", "could", "do", "does", "dont", "explain",
            "fix", "for", "from", "help", "how", "i", "in", "is", "it", "just", "make", "me",
            "my", "of", "on", "or", "please", "show", "tell", "that", "the", "these", "this",
            "to", "we", "what", "why", "with", "would", "you"
        ]
        let genericWords: Set<String> = [
            "analysis", "assistant", "bug", "chat", "conversation", "generation", "help", "issue",
            "message", "naming", "problem", "question", "reply", "request", "summary", "system",
            "title", "titles", "topic"
        ]

        return text
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.isEmpty == false }
            .map { $0.lowercased() }
            .filter { stopWords.contains($0) == false }
            .filter { genericWords.contains($0) == false }
    }
}

@MainActor
struct ConversationNodeNamingService {
    let modelContext: ModelContext

    static let defaultNodeNamingPrompt = """
    Generate a short node title for a chat message.
    Output only one brief title.
    Use the same language as the message.
    For user messages, describe the user's intent with an action phrase like Ask, Request, Compare, Translate, or Summarize.
    For assistant messages, summarize what the assistant did in the reply.
    For system or tool messages, summarize the operation.
    Do not explain. Do not use quotes.
    """

    func renameTurnPreview(turnID: UUID, to title: String) throws {
        let descriptor = FetchDescriptor<Turn>(predicate: #Predicate { $0.id == turnID })
        guard let turn = try modelContext.fetch(descriptor).first else {
            throw ConversationDataError.turnNotFound(turnID)
        }

        let normalizedTitle = normalizedNodeTitle(from: title)
        guard normalizedTitle.isEmpty == false else {
            return
        }

        turn.contentPreview = normalizedTitle
        turn.updatedAt = .now
        try modelContext.save()
    }

    func generateNodeTitle(role: TurnRole, text: String) async throws -> String {
        let settings = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        let modelService = UniversalAIModelService(modelContext: modelContext)
        let activeDescriptor = try modelService.activeProviderDescriptor()
        let overrideModelIdentifier = settings.nodeNamingModelIdentifier?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let descriptor = overrideModelIdentifier.isEmpty
            ? activeDescriptor
            : ModelProviderDescriptor(
                source: activeDescriptor.source,
                providerLabel: activeDescriptor.providerLabel,
                modelIdentifier: overrideModelIdentifier,
                baseURL: activeDescriptor.baseURL,
                apiKey: activeDescriptor.apiKey,
                visionEnabled: activeDescriptor.visionEnabled
            )

        let response = try await modelService.generate(
            using: descriptor,
            request: ModelGenerationRequest(
                normalizedInput: """
                Role: \(role.displayName)
                Message:
                \(text)
                """,
                systemPrompt: resolvedNodeNamingPrompt(from: settings, role: role),
                transcript: [],
                temperature: max(settings.nodeTitleTemperature ?? 0.3, 0)
            )
        )
        let normalized = normalizedNodeTitle(from: response.text)
        if isValidNodeTitle(normalized, originalText: text) {
            return normalized
        }
        return fallbackNodeTitle(for: role, text: text)
    }

    private func resolvedNodeNamingPrompt(from settings: ModelServiceSettings, role: TurnRole) -> String {
        let customPrompt = (settings.customNodeNamingPrompt ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let roleInstructions = "\nCurrent message role: \(role.displayName)."
        return customPrompt.isEmpty ? Self.defaultNodeNamingPrompt + roleInstructions : customPrompt + roleInstructions
    }

    private func normalizedNodeTitle(from rawTitle: String) -> String {
        let firstLine = rawTitle
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "\n", omittingEmptySubsequences: true)
            .first
            .map(String.init) ?? rawTitle

        return firstLine
            .replacingOccurrences(of: "\n", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’ .,:;!?-"))
    }

    private func isValidNodeTitle(_ title: String, originalText: String) -> Bool {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.isEmpty == false else {
            return false
        }

        let lowercased = normalized.lowercased()
        let originalLowercased = originalText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lowercased == originalLowercased {
            return false
        }

        if lowercased.contains("message") || lowercased.contains("reply") || lowercased.contains("response") {
            return false
        }

        let wordCount = normalized.split(whereSeparator: \.isWhitespace).count
        return (2...8).contains(wordCount)
    }

    private func fallbackNodeTitle(for role: TurnRole, text: String) -> String {
        let cleaned = text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard cleaned.isEmpty == false else {
            if containsCJK(text) {
                return role == .assistant ? "助手回复" : "用户请求"
            }
            return role == .assistant ? "Assistant Reply" : "User Request"
        }

        switch role {
        case .user:
            let topic = topicFragment(from: cleaned)
            return topic.isEmpty ? (containsCJK(cleaned) ? "用户消息" : "User Message") : topic
        case .assistant:
            let topic = topicFragment(from: cleaned)
            return topic.isEmpty ? (containsCJK(cleaned) ? "助手回复" : "Assistant Reply") : topic
        case .system:
            return containsCJK(cleaned) ? "系统步骤" : "System Step"
        case .tool:
            return containsCJK(cleaned) ? "工具步骤" : "Tool Step"
        }
    }

    private func topicFragment(from text: String) -> String {
        if containsCJK(text) {
            let segments = text
                .components(separatedBy: CharacterSet(charactersIn: "，。！？；：,.!?;:\n\r"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.isEmpty == false }

            guard let candidate = segments.first else {
                return ""
            }

            if candidate.count <= 12 {
                return candidate
            }

            let prefix = String(candidate.prefix(12)).trimmingCharacters(in: .whitespacesAndNewlines)
            return prefix.isEmpty ? String(candidate.suffix(12)) : prefix
        }

        let stopWords: Set<String> = [
            "a", "an", "and", "are", "at", "be", "can", "do", "explain", "for", "help",
            "how", "i", "is", "me", "my", "of", "please", "show", "summarize", "tell",
            "the", "this", "to", "translate", "what", "with", "you"
        ]
        let tokens = text
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.isEmpty == false }
            .map { $0.lowercased() }
            .filter { stopWords.contains($0) == false }
        return tokens.prefix(4).map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    private func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
        }
    }
}
