import Foundation
import SwiftData

enum AuditHistoryKind: String, Codable, CaseIterable, Sendable {
    case llm
    case tool

    var displayName: String {
        switch self {
        case .llm:
            "LLM"
        case .tool:
            "Tool"
        }
    }
}

enum AuditHistoryStatus: String, Codable, CaseIterable, Sendable {
    case running
    case completed
    case failed
    case cancelled

    var displayName: String {
        rawValue.capitalized
    }
}

@Model
final class AuditHistoryEntry {
    var id: UUID = UUID()
    var kindRawValue: String = AuditHistoryKind.llm.rawValue
    var title: String = ""
    var providerOrToolName: String = ""
    var modelIdentifier: String?
    var startedAt: Date = Date.now
    var completedAt: Date?
    var statusRawValue: String = AuditHistoryStatus.running.rawValue
    var requestPayload: String = ""
    var responsePayload: String?
    var errorText: String?

    init(
        id: UUID = UUID(),
        kind: AuditHistoryKind,
        title: String,
        providerOrToolName: String,
        modelIdentifier: String? = nil,
        startedAt: Date = .now,
        completedAt: Date? = nil,
        status: AuditHistoryStatus = .running,
        requestPayload: String,
        responsePayload: String? = nil,
        errorText: String? = nil
    ) {
        self.id = id
        self.kindRawValue = kind.rawValue
        self.title = title
        self.providerOrToolName = providerOrToolName
        self.modelIdentifier = modelIdentifier
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.statusRawValue = status.rawValue
        self.requestPayload = requestPayload
        self.responsePayload = responsePayload
        self.errorText = errorText
    }

    var kind: AuditHistoryKind {
        get { AuditHistoryKind(rawValue: kindRawValue) ?? .llm }
        set { kindRawValue = newValue.rawValue }
    }

    var status: AuditHistoryStatus {
        get { AuditHistoryStatus(rawValue: statusRawValue) ?? .running }
        set { statusRawValue = newValue.rawValue }
    }
}

enum AuditHistoryDeletionScope: String, Identifiable, CaseIterable, Sendable {
    case all
    case olderThanOneMonth
    case olderThanOneWeek
    case olderThanOneDay
    case today
    case thisMonth
    case thisYear

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:
            "Delete All History"
        case .olderThanOneMonth:
            "Delete Older Than 1 Month"
        case .olderThanOneWeek:
            "Delete Older Than 1 Week"
        case .olderThanOneDay:
            "Delete Older Than 1 Day"
        case .today:
            "Delete Today"
        case .thisMonth:
            "Delete This Month"
        case .thisYear:
            "Delete This Year"
        }
    }

    var confirmationMessage: String {
        switch self {
        case .all:
            "Delete every stored audit history record?"
        case .olderThanOneMonth:
            "Delete audit history older than one month?"
        case .olderThanOneWeek:
            "Delete audit history older than one week?"
        case .olderThanOneDay:
            "Delete audit history older than one day?"
        case .today:
            "Delete today’s audit history?"
        case .thisMonth:
            "Delete this month’s audit history?"
        case .thisYear:
            "Delete this year’s audit history?"
        }
    }
}

@MainActor
struct AuditHistoryStore {
    private static let maxStoredPayloadCharacters = 12000

    let modelContext: ModelContext

    @discardableResult
    func startLLMCall(
        id: UUID = UUID(),
        providerLabel: String,
        modelIdentifier: String,
        requestPayload: String
    ) throws -> AuditHistoryEntry {
        let entry = AuditHistoryEntry(
            id: id,
            kind: .llm,
            title: "LLM Call",
            providerOrToolName: providerLabel,
            modelIdentifier: modelIdentifier,
            requestPayload: requestPayload
        )
        modelContext.insert(entry)
        try modelContext.save()
        return entry
    }

    @discardableResult
    func startToolCall(
        id: UUID = UUID(),
        toolName: String,
        requestPayload: String
    ) throws -> AuditHistoryEntry {
        let entry = AuditHistoryEntry(
            id: id,
            kind: .tool,
            title: "Tool Execution",
            providerOrToolName: toolName,
            requestPayload: requestPayload
        )
        modelContext.insert(entry)
        try modelContext.save()
        return entry
    }

    func completeEntry(
        id: UUID,
        status: AuditHistoryStatus,
        responsePayload: String?,
        errorText: String?
    ) throws {
        let descriptor = FetchDescriptor<AuditHistoryEntry>(predicate: #Predicate { $0.id == id })
        guard let entry = try modelContext.fetch(descriptor).first else {
            return
        }

        entry.completedAt = .now
        entry.status = status
        entry.responsePayload = normalizedPayload(responsePayload)
        entry.errorText = normalizedPayload(errorText)
        try modelContext.save()
    }

    func delete(scope: AuditHistoryDeletionScope) throws {
        let entries = try modelContext.fetch(FetchDescriptor<AuditHistoryEntry>())
        let calendar = Calendar.current
        let now = Date()
        let monthBoundary = calendar.date(byAdding: .month, value: -1, to: now) ?? now
        let weekBoundary = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        let dayBoundary = calendar.date(byAdding: .day, value: -1, to: now) ?? now

        for entry in entries where shouldDelete(
            entry: entry,
            scope: scope,
            calendar: calendar,
            now: now,
            monthBoundary: monthBoundary,
            weekBoundary: weekBoundary,
            dayBoundary: dayBoundary
        ) {
            modelContext.delete(entry)
        }

        try modelContext.save()
    }

    func markRunningEntriesAsFailed(
        completedAt: Date = .now,
        errorText: String = "This call did not finish because Nexus closed before the response was recorded."
    ) throws {
        let runningStatus = AuditHistoryStatus.running.rawValue
        let descriptor = FetchDescriptor<AuditHistoryEntry>(
            predicate: #Predicate { $0.statusRawValue == runningStatus }
        )
        let entries = try modelContext.fetch(descriptor)

        guard entries.isEmpty == false else {
            return
        }

        for entry in entries {
            entry.status = .failed
            entry.completedAt = completedAt
            if normalizedPayload(entry.errorText) == nil {
                entry.errorText = errorText
            }
        }

        try modelContext.save()
    }

    static func prettyJSONString(from data: Data?) -> String? {
        guard let data, data.isEmpty == false else {
            return nil
        }
        if let object = try? JSONSerialization.jsonObject(with: data),
           let prettyData = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
           let string = String(data: prettyData, encoding: .utf8) {
            return truncatedPayload(string)
        }
        return String(data: data, encoding: .utf8).map(truncatedPayload)
    }

    static func makeLLMRequestPayload(
        providerLabel: String,
        modelIdentifier: String,
        request: ModelGenerationRequest
    ) -> String {
        let transcript = request.transcript
            .map { turn in
                let text = turn.displayText
                let truncated = text.count > 320
                    ? String(text.prefix(320)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
                    : text
                return "\(turn.role.displayName): \(truncated)"
            }
            .joined(separator: "\n\n")
        let additionalSystemMessages = request.contextBlocks
            .map { block in
                let preview = block.content.count > 400
                    ? String(block.content.prefix(400)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
                    : block.content
                return "\(block.title) (\(block.content.count) chars):\n\(preview)"
            }
            .joined(separator: "\n\n")

        return """
        Provider: \(providerLabel)
        Model: \(modelIdentifier)

        System Prompt:
        \(request.systemPrompt)

        Context Blocks:
        \(additionalSystemMessages.isEmpty ? "<empty>" : additionalSystemMessages)

        Latest User Input:
        \(request.normalizedInput)

        Transcript:
        \(transcript.isEmpty ? "<empty>" : transcript)
        """
    }

    static func makeLLMResponsePayload(text: String, reasoning: String? = nil) -> String {
        let normalizedReasoning = reasoning?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if normalizedReasoning.isEmpty {
            return text
        }

        return """
        Response:
        \(text)

        Reasoning:
        \(normalizedReasoning)
        """
    }

    private func normalizedPayload(_ payload: String?) -> String? {
        let normalized = payload?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard normalized.isEmpty == false else {
            return nil
        }
        return Self.truncatedPayload(normalized)
    }

    private static func truncatedPayload(_ payload: String) -> String {
        guard payload.count > maxStoredPayloadCharacters else {
            return payload
        }
        let suffix = payload.suffix(maxStoredPayloadCharacters)
        return "… payload truncated …\n" + suffix
    }

    private func shouldDelete(
        entry: AuditHistoryEntry,
        scope: AuditHistoryDeletionScope,
        calendar: Calendar,
        now: Date,
        monthBoundary: Date,
        weekBoundary: Date,
        dayBoundary: Date
    ) -> Bool {
        switch scope {
        case .all:
            return true
        case .olderThanOneMonth:
            return entry.startedAt < monthBoundary
        case .olderThanOneWeek:
            return entry.startedAt < weekBoundary
        case .olderThanOneDay:
            return entry.startedAt < dayBoundary
        case .today:
            return calendar.isDate(entry.startedAt, inSameDayAs: now)
        case .thisMonth:
            return calendar.isDate(entry.startedAt, equalTo: now, toGranularity: .month)
        case .thisYear:
            return calendar.isDate(entry.startedAt, equalTo: now, toGranularity: .year)
        }
    }
}
