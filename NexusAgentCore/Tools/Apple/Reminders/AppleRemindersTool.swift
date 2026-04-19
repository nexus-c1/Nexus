import Foundation
#if canImport(EventKit)
import EventKit
#endif
#if canImport(FoundationModels)
import FoundationModels
#endif

enum AppleRemindersToolAccessMode: String, CaseIterable, Sendable {
    case readOnly
    case readWrite

    nonisolated var allowsWrites: Bool {
        self == .readWrite
    }
}

struct AppleRemindersGroupSummary: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let sourceTitle: String?
    let colorHex: String?
}

enum AppleRemindersToolError: LocalizedError {
    case unavailable
    case permissionDenied
    case writeNotAllowed
    case invalidAction
    case missingTitle
    case missingReminderID
    case invalidDueDate(String)
    case noAllowedLists
    case listNotFound(String)
    case reminderNotFound(String)

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return AppLocalization.string("Apple Reminders is unavailable on this platform.", default: "Apple Reminders is unavailable on this platform.")
        case .permissionDenied:
            return AppLocalization.string("Reminders access is unavailable. Check system permissions for Nexus.", default: "Reminders access is unavailable. Check system permissions for Nexus.")
        case .writeNotAllowed:
            return AppLocalization.string("This Reminders tool is currently configured for read-only access.", default: "This Reminders tool is currently configured for read-only access.")
        case .invalidAction:
            return AppLocalization.string("The Reminders action must be list, create, or update.", default: "The Reminders action must be list, create, or update.")
        case .missingTitle:
            return AppLocalization.string("A reminder title is required for this action.", default: "A reminder title is required for this action.")
        case .missingReminderID:
            return AppLocalization.string("A reminder identifier is required for updates.", default: "A reminder identifier is required for updates.")
        case .invalidDueDate(let rawValue):
            return AppLocalization.format("The due date is invalid: %@", default: "The due date is invalid: %@", rawValue)
        case .noAllowedLists:
            return AppLocalization.string("No Reminders lists are currently allowed by tool settings.", default: "No Reminders lists are currently allowed by tool settings.")
        case .listNotFound(let rawValue):
            return AppLocalization.format("The requested Reminders list could not be found: %@", default: "The requested Reminders list could not be found: %@", rawValue)
        case .reminderNotFound(let rawValue):
            return AppLocalization.format("The requested reminder could not be found: %@", default: "The requested reminder could not be found: %@", rawValue)
        }
    }
}

struct AppleRemindersToolRequest: Sendable {
    let action: String
    let reminderID: String?
    let title: String?
    let notes: String?
    let listID: String?
    let listName: String?
    let dueDate: String?
    let priority: Int?
    let includeCompleted: Bool?
    let completed: Bool?
    let limit: Int?
    let query: String?
}

struct AppleRemindersExecutionResult: Sendable {
    let outputText: String
    let outputJSON: Data
    let resultSummary: String
}

#if canImport(EventKit)
@MainActor
final class AppleRemindersToolService {
    static let shared = AppleRemindersToolService()

    private let eventStore = EKEventStore()

    func authorizationStatus() -> EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .reminder)
    }

    func fetchGroups(requestingAccess: Bool) async -> [AppleRemindersGroupSummary] {
        if requestingAccess {
            do {
                try await ensureAccess()
            } catch {
                return []
            }
        } else {
            let status = authorizationStatus()
            guard status == .fullAccess else {
                return []
            }
        }

        return eventStore.calendars(for: .reminder)
            .sorted {
                if $0.title != $1.title {
                    return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
                }
                return ($0.source.title).localizedCaseInsensitiveCompare($1.source.title) == .orderedAscending
            }
            .map {
                AppleRemindersGroupSummary(
                    id: $0.calendarIdentifier,
                    title: $0.title,
                    sourceTitle: $0.source.title.isEmpty ? nil : $0.source.title,
                    colorHex: $0.cgColor.map(Self.hexString(from:))
                )
            }
    }

    func execute(
        request: AppleRemindersToolRequest,
        configuration: AgentToolConfiguration
    ) async throws -> AppleRemindersExecutionResult {
        try await ensureAccess()

        let action = request.action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch action {
        case "list":
            return try await listReminders(request: request, configuration: configuration)
        case "create":
            guard configuration.remindersAccessMode.allowsWrites else {
                throw AppleRemindersToolError.writeNotAllowed
            }
            return try await createReminder(request: request, configuration: configuration)
        case "update":
            guard configuration.remindersAccessMode.allowsWrites else {
                throw AppleRemindersToolError.writeNotAllowed
            }
            return try await updateReminder(request: request, configuration: configuration)
        default:
            throw AppleRemindersToolError.invalidAction
        }
    }

    private func ensureAccess() async throws {
        let currentStatus = authorizationStatus()
        switch currentStatus {
        case .fullAccess:
            return
        case .notDetermined:
            let granted = try await eventStore.requestFullAccessToReminders()
            guard granted else {
                throw AppleRemindersToolError.permissionDenied
            }
        default:
            throw AppleRemindersToolError.permissionDenied
        }
    }

    private func listReminders(
        request: AppleRemindersToolRequest,
        configuration: AgentToolConfiguration
    ) async throws -> AppleRemindersExecutionResult {
        let calendars = try resolveTargetCalendars(
            configuration: configuration,
            requestedListID: request.listID,
            requestedListName: request.listName
        )
        let fetched = await fetchReminders(in: calendars)
        let includeCompleted = request.includeCompleted ?? false
        let query = request.query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let limit = min(max(request.limit ?? 10, 1), 50)

        let filtered = fetched
            .filter { includeCompleted || $0.isCompleted == false }
            .filter { reminder in
                guard query.isEmpty == false else {
                    return true
                }
                let haystack = [reminder.title, reminder.notes, reminder.calendar.title]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .joined(separator: "\n")
                return haystack.localizedCaseInsensitiveContains(query)
            }
            .sorted(using: sortDescriptors)
        let limited = Array(filtered.prefix(limit))

        let reminderObjects = limited.map(reminderDictionary)
        let summary = AppLocalization.format(
            "Found %lld reminder(s).",
            default: "Found %lld reminder(s).",
            reminderObjects.count
        )
        let outputText = makeListOutputText(reminders: limited, summary: summary)
        let outputJSON = try jsonData([
            "action": "list",
            "count": reminderObjects.count,
            "reminders": reminderObjects,
            "value": outputText
        ])
        return AppleRemindersExecutionResult(
            outputText: outputText,
            outputJSON: outputJSON,
            resultSummary: summary
        )
    }

    private func createReminder(
        request: AppleRemindersToolRequest,
        configuration: AgentToolConfiguration
    ) async throws -> AppleRemindersExecutionResult {
        let normalizedTitle = request.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard normalizedTitle.isEmpty == false else {
            throw AppleRemindersToolError.missingTitle
        }

        let calendar = try resolveSingleTargetCalendar(
            configuration: configuration,
            requestedListID: request.listID,
            requestedListName: request.listName,
            allowDefaultSelection: true
        )
        let reminder = EKReminder(eventStore: eventStore)
        reminder.calendar = calendar
        reminder.title = normalizedTitle
        reminder.notes = normalizedOptionalString(request.notes)
        reminder.priority = clampedPriority(request.priority)
        reminder.dueDateComponents = try parsedDueDateComponents(from: request.dueDate)
        if let completed = request.completed {
            reminder.isCompleted = completed
            reminder.completionDate = completed ? Date() : nil
        }

        try eventStore.save(reminder, commit: true)

        let outputText = makeSingleReminderOutputText(
            header: AppLocalization.string("Created reminder.", default: "Created reminder."),
            reminder: reminder
        )
        let outputJSON = try jsonData([
            "action": "create",
            "reminder": reminderDictionary(reminder),
            "value": outputText
        ])
        let summary = AppLocalization.format(
            "Created reminder in %@.",
            default: "Created reminder in %@.",
            calendar.title
        )
        return AppleRemindersExecutionResult(
            outputText: outputText,
            outputJSON: outputJSON,
            resultSummary: summary
        )
    }

    private func updateReminder(
        request: AppleRemindersToolRequest,
        configuration: AgentToolConfiguration
    ) async throws -> AppleRemindersExecutionResult {
        let reminderID = request.reminderID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard reminderID.isEmpty == false else {
            throw AppleRemindersToolError.missingReminderID
        }
        guard let reminder = eventStore.calendarItem(withIdentifier: reminderID) as? EKReminder else {
            throw AppleRemindersToolError.reminderNotFound(reminderID)
        }
        guard configuration.isReminderGroupAllowed(reminder.calendar.calendarIdentifier) else {
            throw AppleRemindersToolError.reminderNotFound(reminderID)
        }

        if let title = request.title {
            let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard normalizedTitle.isEmpty == false else {
                throw AppleRemindersToolError.missingTitle
            }
            reminder.title = normalizedTitle
        }
        if let notes = request.notes {
            reminder.notes = normalizedOptionalString(notes)
        }
        if request.listID != nil || request.listName != nil {
            reminder.calendar = try resolveSingleTargetCalendar(
                configuration: configuration,
                requestedListID: request.listID,
                requestedListName: request.listName,
                allowDefaultSelection: false
            )
        }
        if request.dueDate != nil {
            reminder.dueDateComponents = try parsedDueDateComponents(from: request.dueDate)
        }
        if let priority = request.priority {
            reminder.priority = clampedPriority(priority)
        }
        if let completed = request.completed {
            reminder.isCompleted = completed
            reminder.completionDate = completed ? (reminder.completionDate ?? Date()) : nil
        }

        try eventStore.save(reminder, commit: true)

        let outputText = makeSingleReminderOutputText(
            header: AppLocalization.string("Updated reminder.", default: "Updated reminder."),
            reminder: reminder
        )
        let outputJSON = try jsonData([
            "action": "update",
            "reminder": reminderDictionary(reminder),
            "value": outputText
        ])
        let summary = AppLocalization.format(
            "Updated reminder in %@.",
            default: "Updated reminder in %@.",
            reminder.calendar.title
        )
        return AppleRemindersExecutionResult(
            outputText: outputText,
            outputJSON: outputJSON,
            resultSummary: summary
        )
    }

    private func resolveTargetCalendars(
        configuration: AgentToolConfiguration,
        requestedListID: String?,
        requestedListName: String?
    ) throws -> [EKCalendar] {
        let allReminderCalendars = eventStore.calendars(for: .reminder)
        let allowedCalendars = allReminderCalendars.filter {
            configuration.isReminderGroupAllowed($0.calendarIdentifier)
        }
        guard allowedCalendars.isEmpty == false else {
            throw AppleRemindersToolError.noAllowedLists
        }

        let normalizedListID = requestedListID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if normalizedListID.isEmpty == false {
            guard let matchedCalendar = allowedCalendars.first(where: {
                $0.calendarIdentifier.caseInsensitiveCompare(normalizedListID) == .orderedSame
            }) else {
                throw AppleRemindersToolError.listNotFound(normalizedListID)
            }
            return [matchedCalendar]
        }

        let normalizedListName = requestedListName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if normalizedListName.isEmpty == false {
            guard let matchedCalendar = allowedCalendars.first(where: {
                $0.title.caseInsensitiveCompare(normalizedListName) == .orderedSame
            }) else {
                throw AppleRemindersToolError.listNotFound(normalizedListName)
            }
            return [matchedCalendar]
        }

        return allowedCalendars
    }

    private func resolveSingleTargetCalendar(
        configuration: AgentToolConfiguration,
        requestedListID: String?,
        requestedListName: String?,
        allowDefaultSelection: Bool
    ) throws -> EKCalendar {
        let calendars = try resolveTargetCalendars(
            configuration: configuration,
            requestedListID: requestedListID,
            requestedListName: requestedListName
        )
        if calendars.count == 1 || allowDefaultSelection {
            return calendars.first!
        }

        throw AppleRemindersToolError.listNotFound(
            AppLocalization.string("Specify a single Reminders list.", default: "Specify a single Reminders list.")
        )
    }

    private func fetchReminders(in calendars: [EKCalendar]) async -> [EKReminder] {
        await withCheckedContinuation { continuation in
            let predicate = eventStore.predicateForReminders(in: calendars)
            eventStore.fetchReminders(matching: predicate) { reminders in
                continuation.resume(returning: reminders ?? [])
            }
        }
    }

    private func parsedDueDateComponents(from rawValue: String?) throws -> DateComponents? {
        guard let rawValue else {
            return nil
        }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return nil
        }

        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFormatter.date(from: trimmed) ?? ISO8601DateFormatter().date(from: trimmed) {
            return Calendar.current.dateComponents(in: .current, from: date)
        }

        let dayFormatter = DateFormatter()
        dayFormatter.calendar = Calendar(identifier: .gregorian)
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.timeZone = .current
        dayFormatter.dateFormat = "yyyy-MM-dd"
        if let date = dayFormatter.date(from: trimmed) {
            return Calendar.current.dateComponents([.year, .month, .day], from: date)
        }

        throw AppleRemindersToolError.invalidDueDate(trimmed)
    }

    private func normalizedOptionalString(_ rawValue: String?) -> String? {
        guard let rawValue else {
            return nil
        }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func clampedPriority(_ rawValue: Int?) -> Int {
        min(max(rawValue ?? 0, 0), 9)
    }

    private func reminderDictionary(_ reminder: EKReminder) -> [String: Any] {
        [
            "id": reminder.calendarItemIdentifier,
            "title": reminder.title ?? "",
            "notes": reminder.notes ?? "",
            "listID": reminder.calendar.calendarIdentifier,
            "listName": reminder.calendar.title,
            "dueDate": dueDateString(for: reminder),
            "priority": reminder.priority,
            "completed": reminder.isCompleted
        ]
    }

    private func makeListOutputText(reminders: [EKReminder], summary: String) -> String {
        guard reminders.isEmpty == false else {
            return summary
        }

        let lines = reminders.map { reminder in
            var segments = [
                "id: \(reminder.calendarItemIdentifier)",
                "title: \(reminder.title ?? "")",
                "list: \(reminder.calendar.title)",
                "completed: \(reminder.isCompleted ? "yes" : "no")"
            ]
            let dueDate = dueDateString(for: reminder)
            if dueDate.isEmpty == false {
                segments.append("due: \(dueDate)")
            }
            if reminder.priority > 0 {
                segments.append("priority: \(reminder.priority)")
            }
            var line = "- " + segments.joined(separator: " | ")
            if let notes = normalizedOptionalString(reminder.notes) {
                line += "\n  notes: \(notes)"
            }
            return line
        }

        return ([summary] + lines).joined(separator: "\n")
    }

    private func makeSingleReminderOutputText(header: String, reminder: EKReminder) -> String {
        makeListOutputText(reminders: [reminder], summary: header)
    }

    private func dueDateString(for reminder: EKReminder) -> String {
        guard let components = reminder.dueDateComponents else {
            return ""
        }
        if let date = components.date {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.string(from: date)
        }

        let year = components.year.map(String.init) ?? "0000"
        let month = components.month.map { String(format: "%02d", $0) } ?? "00"
        let day = components.day.map { String(format: "%02d", $0) } ?? "00"
        return "\(year)-\(month)-\(day)"
    }

    private func jsonData(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    private static func hexString(from color: CGColor) -> String {
        guard let converted = color.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              intent: .defaultIntent,
                                              options: nil),
              let components = converted.components,
              components.count >= 3 else {
            return "#000000"
        }

        let red = Int((components[0] * 255).rounded())
        let green = Int((components[1] * 255).rounded())
        let blue = Int((components[2] * 255).rounded())
        return String(format: "#%02X%02X%02X", red, green, blue)
    }

    private var sortDescriptors: [SortDescriptor<EKReminder>] {
        [
            SortDescriptor(\.isCompleted, order: .forward),
            SortDescriptor(\.priority, order: .reverse),
            SortDescriptor(\.title, comparator: .localizedStandard)
        ]
    }
}
#endif

#if canImport(FoundationModels)
struct AppleRemindersTool: Tool {
    let name = AgentToolName.appleReminders.rawValue
    let description = "Read, create, and update reminders in Apple Reminders, limited by the app's tool settings."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Action to perform: list, create, or update")
        var action: String

        @Guide(description: "Existing reminder identifier for update actions")
        var reminderID: String?

        @Guide(description: "Reminder title for create or update")
        var title: String?

        @Guide(description: "Optional reminder notes")
        var notes: String?

        @Guide(description: "Target Reminders list identifier")
        var listID: String?

        @Guide(description: "Target Reminders list name")
        var listName: String?

        @Guide(description: "Optional due date in ISO 8601 or yyyy-MM-dd format")
        var dueDate: String?

        @Guide(description: "Priority from 0 to 9")
        var priority: Int?

        @Guide(description: "Include completed reminders in list results")
        var includeCompleted: Bool?

        @Guide(description: "Mark the reminder completed or incomplete on update")
        var completed: Bool?

        @Guide(description: "Maximum number of reminders to return for list")
        var limit: Int?

        @Guide(description: "Optional text query for title or notes matching")
        var query: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let requestObject: [String: Any] = [
            "action": arguments.action,
            "reminderID": arguments.reminderID ?? NSNull(),
            "title": arguments.title ?? NSNull(),
            "notes": arguments.notes ?? NSNull(),
            "listID": arguments.listID ?? NSNull(),
            "listName": arguments.listName ?? NSNull(),
            "dueDate": arguments.dueDate ?? NSNull(),
            "priority": arguments.priority ?? NSNull(),
            "includeCompleted": arguments.includeCompleted ?? NSNull(),
            "completed": arguments.completed ?? NSNull(),
            "limit": arguments.limit ?? NSNull(),
            "query": arguments.query ?? NSNull(),
        ]
        let inputJSON = try JSONSerialization.data(withJSONObject: requestObject, options: [.sortedKeys])
        let toolCallID = try? await bridge.startToolCall(name: name, inputJSON: inputJSON)

        do {
#if canImport(EventKit)
            let result = try await AppleRemindersToolService.shared.execute(
                request: AppleRemindersToolRequest(
                    action: arguments.action,
                    reminderID: arguments.reminderID,
                    title: arguments.title,
                    notes: arguments.notes,
                    listID: arguments.listID,
                    listName: arguments.listName,
                    dueDate: arguments.dueDate,
                    priority: arguments.priority,
                    includeCompleted: arguments.includeCompleted,
                    completed: arguments.completed,
                    limit: arguments.limit,
                    query: arguments.query
                ),
                configuration: bridge.toolConfiguration
            )
#else
            throw AppleRemindersToolError.unavailable
#endif
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: result.outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: result.resultSummary
                )
            }
            return result.outputText
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .appleReminders,
                fallbackReason: "Check Reminders permissions and tool settings, then try again.",
                error: error
            )
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .failed,
                    outputJSON: nil,
                    errorCode: failure.code,
                    errorText: failure.message,
                    resultSummary: nil
                )
            }
            return failure.message
        }
    }
}
#endif
