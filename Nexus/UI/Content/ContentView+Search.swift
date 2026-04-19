import Foundation
import SwiftUI
import SwiftData

struct ConversationSidebarSearchMatch: Sendable {
    let snippet: String
    let matchedTurnCount: Int
}

extension ContentView {
    var conversationSearchTaskKey: String {
        let query = normalizedConversationSearchQuery
        guard query.isEmpty == false else {
            return "empty"
        }

        let conversationSignature = visibleConversations
            .map { "\($0.id.uuidString)#\($0.updatedAt.timeIntervalSinceReferenceDate)" }
            .joined(separator: "|")
        return "\(query)#\(conversationSignature)"
    }

    var normalizedConversationSearchQuery: String {
        conversationSearchText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    var showsConversationSearchProgress: Bool {
        isBuildingConversationSearchIndex && totalConversationCountToIndex > 0
    }

    var conversationSearchProgressValue: Double {
        guard totalConversationCountToIndex > 0 else {
            return 0
        }
        return Double(indexedConversationCount) / Double(totalConversationCountToIndex)
    }

    func conversationSearchSubtitle(
        fallback: String,
        for conversation: Conversation
    ) -> String {
        guard normalizedConversationSearchQuery.isEmpty == false,
              let match = conversationSearchMatchesByID[conversation.id],
              match.snippet.isEmpty == false else {
            return fallback
        }

        let trimmedTitle = conversation.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if match.snippet.compare(trimmedTitle, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame {
            return fallback
        }

        if match.matchedTurnCount > 1 {
            return AppLocalization.format(
                "%@ · %lld matches",
                default: "%@ · %lld matches",
                match.snippet,
                Int64(match.matchedTurnCount)
            )
        }

        return match.snippet
    }

    @MainActor
    func rebuildConversationSearchIndexIfNeeded() async {
        let query = normalizedConversationSearchQuery
        guard query.isEmpty == false else {
            conversationSearchMatchesByID = [:]
            isBuildingConversationSearchIndex = false
            indexedConversationCount = 0
            totalConversationCountToIndex = 0
            return
        }

        let searchableConversations = visibleConversations
        guard searchableConversations.isEmpty == false else {
            conversationSearchMatchesByID = [:]
            isBuildingConversationSearchIndex = false
            indexedConversationCount = 0
            totalConversationCountToIndex = 0
            return
        }

        isBuildingConversationSearchIndex = true
        indexedConversationCount = 0
        totalConversationCountToIndex = searchableConversations.count

        let searchableConversationIDs = Set(searchableConversations.map(\.id))
        let fetchedTurns = (try? modelContext.fetch(FetchDescriptor<Turn>())) ?? []
        let searchableTurns = fetchedTurns.filter { searchableConversationIDs.contains($0.conversationID) }
        let searchableTurnIDs = Set(searchableTurns.map(\.id))
        let fetchedParts = (try? modelContext.fetch(FetchDescriptor<MessagePart>())) ?? []
        let searchableParts = fetchedParts.filter { part in
            searchableTurnIDs.contains(part.turnID) &&
            part.partType != .attachment
        }

        let turnsByConversationID = Dictionary(grouping: searchableTurns, by: \.conversationID)
        let partsByTurnID = Dictionary(grouping: searchableParts, by: \.turnID)
        var matchesByID: [UUID: ConversationSidebarSearchMatch] = [:]

        for (index, conversation) in searchableConversations.enumerated() {
            if Task.isCancelled {
                return
            }

            let titleText = conversation.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let titleMatch = snippet(in: titleText, matching: query)
            var matchedTurnCount = 0
            var bestSnippet = titleMatch

            let conversationTurns = (turnsByConversationID[conversation.id] ?? [])
                .sorted { $0.createdAt > $1.createdAt }

            for turn in conversationTurns {
                if Task.isCancelled {
                    return
                }

                let parts = (partsByTurnID[turn.id] ?? [])
                    .sorted { $0.ordinal < $1.ordinal }
                let text = parts
                    .compactMap(\.text)
                    .joined()
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedText = text.isEmpty ? turn.contentPreview : text

                guard let snippet = snippet(in: resolvedText, matching: query) else {
                    continue
                }

                matchedTurnCount += 1
                if bestSnippet == nil {
                    bestSnippet = snippet
                }
            }

            if let bestSnippet {
                matchesByID[conversation.id] = ConversationSidebarSearchMatch(
                    snippet: bestSnippet,
                    matchedTurnCount: max(matchedTurnCount, titleMatch == nil ? 0 : 1)
                )
            }

            indexedConversationCount = index + 1
            if index.isMultiple(of: 8) {
                conversationSearchMatchesByID = matchesByID
                await Task.yield()
            }
        }

        if Task.isCancelled {
            return
        }

        conversationSearchMatchesByID = matchesByID
        indexedConversationCount = searchableConversations.count
        isBuildingConversationSearchIndex = false
    }

    private func snippet(in text: String, matching query: String) -> String? {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedText.isEmpty == false else {
            return nil
        }

        let rangeOptions: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        guard let matchRange = trimmedText.range(of: query, options: rangeOptions) else {
            return nil
        }

        let characterCount = trimmedText.count
        let matchStart = trimmedText.distance(from: trimmedText.startIndex, to: matchRange.lowerBound)
        let matchEnd = trimmedText.distance(from: trimmedText.startIndex, to: matchRange.upperBound)
        let lowerBound = max(matchStart - 42, 0)
        let upperBound = min(matchEnd + 42, characterCount)
        let startIndex = trimmedText.index(trimmedText.startIndex, offsetBy: lowerBound)
        let endIndex = trimmedText.index(trimmedText.startIndex, offsetBy: upperBound)
        let excerpt = trimmedText[startIndex..<endIndex].trimmingCharacters(in: .whitespacesAndNewlines)

        var prefix = lowerBound > 0 ? "…" : ""
        var suffix = upperBound < characterCount ? "…" : ""
        if excerpt.hasPrefix("…") {
            prefix = ""
        }
        if excerpt.hasSuffix("…") {
            suffix = ""
        }
        return "\(prefix)\(excerpt)\(suffix)"
    }
}
