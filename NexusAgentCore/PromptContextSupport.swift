import Foundation

public enum ModelPromptContextBlockKind: String, Sendable, Equatable {
    case context
    case compactBoundary
    case compactSummary
    case recentConversation
}

public struct ModelPromptContextBlock: Sendable, Equatable {
    public let title: String
    public let content: String
    public let kind: ModelPromptContextBlockKind

    public init(
        title: String,
        content: String,
        kind: ModelPromptContextBlockKind = .context
    ) {
        self.title = title
        self.content = content
        self.kind = kind
    }

    public var renderedMessage: String {
        """
        \(title):
        \(content)
        """
    }
}

public struct PreparedTranscriptLayout<T>: Sendable where T: Sendable {
    public let transcript: [T]
    public let contextBlocks: [ModelPromptContextBlock]
    public let didCompact: Bool
    public let omittedTurnCount: Int
    public let preservedTurnCount: Int

    public init(
        transcript: [T],
        contextBlocks: [ModelPromptContextBlock],
        didCompact: Bool,
        omittedTurnCount: Int,
        preservedTurnCount: Int
    ) {
        self.transcript = transcript
        self.contextBlocks = contextBlocks
        self.didCompact = didCompact
        self.omittedTurnCount = omittedTurnCount
        self.preservedTurnCount = preservedTurnCount
    }
}

public enum AgentPromptContextSupport {
    public static func prepareTranscriptLayout<T>(
        transcript: [T],
        automaticTranscriptCompactionEnabled: Bool,
        automaticTranscriptRecentTurnLimit: Int,
        automaticTranscriptTurnCharacterLimit: Int,
        displayText: (T) -> String,
        roleDisplayName: (T) -> String,
        rebuild: (T, String) -> T
    ) -> PreparedTranscriptLayout<T> where T: Sendable {
        let normalizedTranscript = transcript.map { turn in
            rebuild(
                turn,
                truncatedConversationText(
                    displayText(turn),
                    limit: automaticTranscriptTurnCharacterLimit
                )
            )
        }

        guard automaticTranscriptCompactionEnabled else {
            return PreparedTranscriptLayout(
                transcript: normalizedTranscript,
                contextBlocks: [],
                didCompact: false,
                omittedTurnCount: 0,
                preservedTurnCount: normalizedTranscript.count
            )
        }

        let preservedTurns = preservedTranscriptSuffix(
            from: normalizedTranscript,
            recentTurnLimit: automaticTranscriptRecentTurnLimit,
            turnCharacterLimit: automaticTranscriptTurnCharacterLimit,
            roleDisplayName: roleDisplayName,
            displayText: displayText
        )
        guard preservedTurns.count < normalizedTranscript.count else {
            return PreparedTranscriptLayout(
                transcript: normalizedTranscript,
                contextBlocks: [],
                didCompact: false,
                omittedTurnCount: 0,
                preservedTurnCount: normalizedTranscript.count
            )
        }

        let omittedTurnCount = normalizedTranscript.count - preservedTurns.count
        let olderTurns = Array(normalizedTranscript.dropLast(preservedTurns.count))
        let summary = compactEarlierTranscriptSummary(
            from: olderTurns,
            displayText: displayText,
            roleDisplayName: roleDisplayName
        )

        var contextBlocks = [
            compactionBoundaryBlock(
                omittedTurnCount: omittedTurnCount,
                preservedTurnCount: preservedTurns.count
            )
        ]

        if summary.isEmpty == false {
            contextBlocks.append(
                ModelPromptContextBlock(
                    title: "Earlier conversation summary",
                    content: summary,
                    kind: .compactSummary
                )
            )
        }

        return PreparedTranscriptLayout(
            transcript: preservedTurns,
            contextBlocks: contextBlocks,
            didCompact: true,
            omittedTurnCount: omittedTurnCount,
            preservedTurnCount: preservedTurns.count
        )
    }

    public static func prepareTranscriptContext<T>(
        transcript: [T],
        automaticTranscriptCompactionEnabled: Bool,
        automaticTranscriptRecentTurnLimit: Int,
        automaticTranscriptTurnCharacterLimit: Int,
        displayText: (T) -> String,
        roleDisplayName: (T) -> String,
        rebuild: (T, String) -> T
    ) -> (transcript: [T], summaryBlock: ModelPromptContextBlock?) where T: Sendable {
        let layout = prepareTranscriptLayout(
            transcript: transcript,
            automaticTranscriptCompactionEnabled: automaticTranscriptCompactionEnabled,
            automaticTranscriptRecentTurnLimit: automaticTranscriptRecentTurnLimit,
            automaticTranscriptTurnCharacterLimit: automaticTranscriptTurnCharacterLimit,
            displayText: displayText,
            roleDisplayName: roleDisplayName,
            rebuild: rebuild
        )
        return (
            layout.transcript,
            layout.contextBlocks.first(where: { $0.kind == .compactSummary })
        )
    }

    public static func recentConversationBlock<T>(
        transcript: [T],
        turnLimit: Int,
        roleDisplayName: (T) -> String,
        displayText: (T) -> String,
        title: String = "Recent Conversation"
    ) -> ModelPromptContextBlock? {
        let normalizedTurnLimit = max(turnLimit, 2)
        let content = transcript.suffix(normalizedTurnLimit).map { turn in
            "\(roleDisplayName(turn)): \(displayText(turn))"
        }.joined(separator: "\n")

        guard content.isEmpty == false else {
            return nil
        }
        return ModelPromptContextBlock(
            title: title,
            content: content,
            kind: .recentConversation
        )
    }

    public static func compactEarlierTranscriptSummary<T>(
        from transcript: [T],
        displayText: (T) -> String,
        roleDisplayName: (T) -> String
    ) -> String {
        let groupedFragments: [String] = stride(from: 0, to: transcript.count, by: 4).map { start in
            let chunk = Array(transcript[start..<min(start + 4, transcript.count)])
            let renderedChunk = chunk.map { turn in
                let role = roleDisplayName(turn)
                let text = truncatedConversationText(displayText(turn), limit: 220)
                return "\(role): \(text)"
            }.joined(separator: " | ")
            let chunkIndex = (start / 4) + 1
            return "[\(chunkIndex)] \(renderedChunk)"
        }

        let joined = groupedFragments.joined(separator: "\n")
        return truncatedConversationText(joined, limit: 1800)
    }

    public static func truncatedConversationText(_ text: String, limit: Int) -> String {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.count > limit else {
            return normalized
        }
        return String(normalized.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines) + "..."
    }

    private static func preservedTranscriptSuffix<T>(
        from transcript: [T],
        recentTurnLimit: Int,
        turnCharacterLimit: Int,
        roleDisplayName: (T) -> String,
        displayText: (T) -> String
    ) -> [T] {
        let maximumTurns = max(recentTurnLimit, 2)
        let characterBudget = max(maximumTurns * max(turnCharacterLimit, 120), 480)
        var preserved = [T]()
        var usedCharacters = 0

        for turn in transcript.reversed() {
            let estimatedCharacters = roleDisplayName(turn).count + displayText(turn).count + 2
            if preserved.count >= 2 && (preserved.count >= maximumTurns || usedCharacters + estimatedCharacters > characterBudget) {
                break
            }
            preserved.append(turn)
            usedCharacters += estimatedCharacters
        }

        if preserved.count < min(2, transcript.count) {
            preserved = Array(transcript.suffix(min(2, transcript.count))).reversed()
        }

        return preserved.reversed()
    }

    private static func compactionBoundaryBlock(
        omittedTurnCount: Int,
        preservedTurnCount: Int
    ) -> ModelPromptContextBlock {
        ModelPromptContextBlock(
            title: "Conversation compacted",
            content: """
            Earlier transcript was automatically compressed to preserve context budget.
            Omitted turns: \(omittedTurnCount)
            Preserved recent turns: \(preservedTurnCount)
            """,
            kind: .compactBoundary
        )
    }
}
