import Foundation

struct WatchProjectedMessagePart: Identifiable, Sendable {
    let id: UUID
    let ordinal: Int
    let partType: WatchMessagePartType
    let text: String?
}

struct WatchProjectedTurn: Identifiable, Sendable {
    let id: UUID
    let role: WatchTurnRole
    let status: WatchTurnStatus
    let createdAt: Date
    let contentPreview: String
    let parts: [WatchProjectedMessagePart]

    var hasThinkingPlaceholder: Bool {
        let combined = parts
            .sorted { $0.ordinal < $1.ordinal }
            .compactMap(\.text)
            .joined()
        let resolved = combined.isEmpty ? contentPreview : combined
        return WatchAppLocalization.isThinkingPlaceholderText(resolved)
    }

    var displayText: String {
        let combined = parts
            .sorted { $0.ordinal < $1.ordinal }
            .compactMap(\.text)
            .joined()
        let resolved = combined.isEmpty ? contentPreview : combined

        if hasThinkingPlaceholder {
            return ""
        }
        if status == .failed && resolved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return WatchAppLocalization.generationFailedLabel
        }
        return resolved
    }
}

struct WatchConversationSummary: Identifiable, Hashable {
    let id: UUID
    let title: String
    let preview: String
    let updatedAt: Date
    let projectTitle: String?
}

struct WatchProjectSummary: Identifiable, Hashable {
    let id: UUID
    let title: String
    let storageLabel: String
    let conversationCount: Int
    let updatedAt: Date
}
