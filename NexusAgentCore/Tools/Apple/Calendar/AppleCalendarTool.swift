import Foundation
#if canImport(EventKit)
import EventKit
#endif
#if canImport(FoundationModels)
import FoundationModels
#endif

enum AppleCalendarToolAccessMode: String, CaseIterable, Sendable {
    case readOnly
    case readWrite

    nonisolated var allowsWrites: Bool {
        self == .readWrite
    }
}

enum AppleCalendarToolError: LocalizedError {
    case unavailable
    case permissionDenied
    case writeNotAllowed
    case invalidAction
    case missingTitle
    case missingEventID
    case missingStartDate
    case invalidDate(String)
    case invalidDateRange
    case noAllowedCalendars
    case calendarNotFound(String)
    case eventNotFound(String)

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return AppLocalization.string("Apple Calendar is unavailable on this platform.", default: "Apple Calendar is unavailable on this platform.")
        case .permissionDenied:
            return AppLocalization.string("Calendar access is unavailable. Check system permissions for Nexus.", default: "Calendar access is unavailable. Check system permissions for Nexus.")
        case .writeNotAllowed:
            return AppLocalization.string("This Calendar tool is currently configured for read-only access.", default: "This Calendar tool is currently configured for read-only access.")
        case .invalidAction:
            return AppLocalization.string("The Calendar action must be list, create, or update.", default: "The Calendar action must be list, create, or update.")
        case .missingTitle:
            return AppLocalization.string("An event title is required for this action.", default: "An event title is required for this action.")
        case .missingEventID:
            return AppLocalization.string("An event identifier is required for updates.", default: "An event identifier is required for updates.")
        case .missingStartDate:
            return AppLocalization.string("A start date is required for this action.", default: "A start date is required for this action.")
        case .invalidDate(let rawValue):
            return AppLocalization.format("The event date is invalid: %@", default: "The event date is invalid: %@", rawValue)
        case .invalidDateRange:
            return AppLocalization.string("The event end date must be later than the start date.", default: "The event end date must be later than the start date.")
        case .noAllowedCalendars:
            return AppLocalization.string("No calendars are currently allowed by tool settings.", default: "No calendars are currently allowed by tool settings.")
        case .calendarNotFound(let rawValue):
            return AppLocalization.format("The requested calendar could not be found: %@", default: "The requested calendar could not be found: %@", rawValue)
        case .eventNotFound(let rawValue):
            return AppLocalization.format("The requested event could not be found: %@", default: "The requested event could not be found: %@", rawValue)
        }
    }
}

struct AppleCalendarToolRequest: Sendable {
    let action: String
    let eventID: String?
    let title: String?
    let notes: String?
    let calendarID: String?
    let calendarName: String?
    let startDate: String?
    let endDate: String?
    let location: String?
    let query: String?
    let allDay: Bool?
    let includePast: Bool?
    let limit: Int?
}

struct AppleCalendarExecutionResult: Sendable {
    let outputText: String
    let outputJSON: Data
    let resultSummary: String
}

#if canImport(EventKit)
@MainActor
final class AppleCalendarToolService {
    static let shared = AppleCalendarToolService()

    private let eventStore = EKEventStore()

    func authorizationStatus() -> EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: .event)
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

        return eventStore.calendars(for: .event)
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
        request: AppleCalendarToolRequest,
        configuration: AgentToolConfiguration
    ) async throws -> AppleCalendarExecutionResult {
        try await ensureAccess()

        switch request.action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "list":
            return try listEvents(request: request, configuration: configuration)
        case "create":
            guard configuration.calendarAccessMode.allowsWrites else {
                throw AppleCalendarToolError.writeNotAllowed
            }
            return try createEvent(request: request, configuration: configuration)
        case "update":
            guard configuration.calendarAccessMode.allowsWrites else {
                throw AppleCalendarToolError.writeNotAllowed
            }
            return try updateEvent(request: request, configuration: configuration)
        default:
            throw AppleCalendarToolError.invalidAction
        }
    }

    private func ensureAccess() async throws {
        let currentStatus = authorizationStatus()
        switch currentStatus {
        case .fullAccess:
            return
        case .notDetermined:
            let granted = try await eventStore.requestFullAccessToEvents()
            guard granted else {
                throw AppleCalendarToolError.permissionDenied
            }
        default:
            throw AppleCalendarToolError.permissionDenied
        }
    }

    private func listEvents(
        request: AppleCalendarToolRequest,
        configuration: AgentToolConfiguration
    ) throws -> AppleCalendarExecutionResult {
        let calendars = try resolveTargetCalendars(
            configuration: configuration,
            requestedCalendarID: request.calendarID,
            requestedCalendarName: request.calendarName
        )
        let includePast = request.includePast ?? false
        let lowerBound = try parsedDateBound(from: request.startDate, asUpperBound: false)
            ?? (includePast ? Date().addingTimeInterval(-60 * 60 * 24 * 30) : Date())
        let upperBound = try parsedDateBound(from: request.endDate, asUpperBound: true)
            ?? Date().addingTimeInterval(60 * 60 * 24 * 180)
        guard upperBound >= lowerBound else {
            throw AppleCalendarToolError.invalidDateRange
        }

        let events = eventStore.events(matching: eventStore.predicateForEvents(withStart: lowerBound, end: upperBound, calendars: calendars))
        let limit = min(max(request.limit ?? 10, 1), 50)
        let query = request.query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let filtered = events
            .filter { event in
                guard query.isEmpty == false else {
                    return true
                }
                let haystack = [event.title, event.notes, event.location, event.calendar.title]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .joined(separator: "\n")
                return haystack.localizedCaseInsensitiveContains(query)
            }
            .sorted { lhs, rhs in
                if lhs.startDate != rhs.startDate {
                    return lhs.startDate < rhs.startDate
                }
                return (lhs.title ?? "").localizedCaseInsensitiveCompare(rhs.title ?? "") == .orderedAscending
            }
        let limited = Array(filtered.prefix(limit))
        let eventObjects = limited.map(eventDictionary)
        let summary = AppLocalization.format(
            "Found %lld event(s).",
            default: "Found %lld event(s).",
            eventObjects.count
        )
        let outputText = makeListOutputText(events: limited, summary: summary)
        let outputJSON = try jsonData([
            "action": "list",
            "count": eventObjects.count,
            "events": eventObjects,
            "value": outputText
        ])
        return AppleCalendarExecutionResult(outputText: outputText, outputJSON: outputJSON, resultSummary: summary)
    }

    private func createEvent(
        request: AppleCalendarToolRequest,
        configuration: AgentToolConfiguration
    ) throws -> AppleCalendarExecutionResult {
        let normalizedTitle = request.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard normalizedTitle.isEmpty == false else {
            throw AppleCalendarToolError.missingTitle
        }
        let startDate = try requireDate(request.startDate)
        let endDate = try resolvedEndDate(startDate: startDate, endDateString: request.endDate, allDay: request.allDay ?? false)
        let calendar = try resolveSingleTargetCalendar(
            configuration: configuration,
            requestedCalendarID: request.calendarID,
            requestedCalendarName: request.calendarName,
            allowDefaultSelection: true
        )

        let event = EKEvent(eventStore: eventStore)
        event.calendar = calendar
        event.title = normalizedTitle
        event.notes = normalizedOptionalString(request.notes)
        event.location = normalizedOptionalString(request.location)
        event.startDate = startDate
        event.endDate = endDate
        event.isAllDay = request.allDay ?? false
        try eventStore.save(event, span: .thisEvent, commit: true)

        let outputText = makeSingleEventOutputText(
            header: AppLocalization.string("Created event.", default: "Created event."),
            event: event
        )
        let outputJSON = try jsonData([
            "action": "create",
            "event": eventDictionary(event),
            "value": outputText
        ])
        let summary = AppLocalization.format("Created event in %@.", default: "Created event in %@.", calendar.title)
        return AppleCalendarExecutionResult(outputText: outputText, outputJSON: outputJSON, resultSummary: summary)
    }

    private func updateEvent(
        request: AppleCalendarToolRequest,
        configuration: AgentToolConfiguration
    ) throws -> AppleCalendarExecutionResult {
        let eventID = request.eventID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard eventID.isEmpty == false else {
            throw AppleCalendarToolError.missingEventID
        }
        guard let event = eventStore.event(withIdentifier: eventID) else {
            throw AppleCalendarToolError.eventNotFound(eventID)
        }
        guard configuration.isCalendarGroupAllowed(event.calendar.calendarIdentifier) else {
            throw AppleCalendarToolError.eventNotFound(eventID)
        }

        if let title = request.title {
            let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard normalizedTitle.isEmpty == false else {
                throw AppleCalendarToolError.missingTitle
            }
            event.title = normalizedTitle
        }
        if let notes = request.notes {
            event.notes = normalizedOptionalString(notes)
        }
        if let location = request.location {
            event.location = normalizedOptionalString(location)
        }
        if request.calendarID != nil || request.calendarName != nil {
            event.calendar = try resolveSingleTargetCalendar(
                configuration: configuration,
                requestedCalendarID: request.calendarID,
                requestedCalendarName: request.calendarName,
                allowDefaultSelection: false
            )
        }
        let currentStartDate = event.startDate ?? Date()
        let updatedStartDate = try parsedDate(from: request.startDate) ?? currentStartDate
        let updatedAllDay = request.allDay ?? event.isAllDay
        event.startDate = updatedStartDate
        event.endDate = try resolvedEndDate(startDate: updatedStartDate, endDateString: request.endDate, allDay: updatedAllDay, fallbackEndDate: event.endDate)
        event.isAllDay = updatedAllDay
        try eventStore.save(event, span: .thisEvent, commit: true)

        let outputText = makeSingleEventOutputText(
            header: AppLocalization.string("Updated event.", default: "Updated event."),
            event: event
        )
        let outputJSON = try jsonData([
            "action": "update",
            "event": eventDictionary(event),
            "value": outputText
        ])
        let summary = AppLocalization.format("Updated event in %@.", default: "Updated event in %@.", event.calendar.title)
        return AppleCalendarExecutionResult(outputText: outputText, outputJSON: outputJSON, resultSummary: summary)
    }

    private func resolveTargetCalendars(
        configuration: AgentToolConfiguration,
        requestedCalendarID: String?,
        requestedCalendarName: String?
    ) throws -> [EKCalendar] {
        let allCalendars = eventStore.calendars(for: .event)
        let allowedCalendars = allCalendars.filter { configuration.isCalendarGroupAllowed($0.calendarIdentifier) }
        guard allowedCalendars.isEmpty == false else {
            throw AppleCalendarToolError.noAllowedCalendars
        }

        let normalizedCalendarID = requestedCalendarID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if normalizedCalendarID.isEmpty == false {
            guard let calendar = allowedCalendars.first(where: {
                $0.calendarIdentifier.caseInsensitiveCompare(normalizedCalendarID) == .orderedSame
            }) else {
                throw AppleCalendarToolError.calendarNotFound(normalizedCalendarID)
            }
            return [calendar]
        }

        let normalizedCalendarName = requestedCalendarName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if normalizedCalendarName.isEmpty == false {
            guard let calendar = allowedCalendars.first(where: {
                $0.title.caseInsensitiveCompare(normalizedCalendarName) == .orderedSame
            }) else {
                throw AppleCalendarToolError.calendarNotFound(normalizedCalendarName)
            }
            return [calendar]
        }

        return allowedCalendars
    }

    private func resolveSingleTargetCalendar(
        configuration: AgentToolConfiguration,
        requestedCalendarID: String?,
        requestedCalendarName: String?,
        allowDefaultSelection: Bool
    ) throws -> EKCalendar {
        let calendars = try resolveTargetCalendars(
            configuration: configuration,
            requestedCalendarID: requestedCalendarID,
            requestedCalendarName: requestedCalendarName
        )
        if calendars.count == 1 || allowDefaultSelection {
            return calendars.first!
        }
        throw AppleCalendarToolError.calendarNotFound(
            AppLocalization.string("Specify a single calendar.", default: "Specify a single calendar.")
        )
    }

    private func requireDate(_ rawValue: String?) throws -> Date {
        guard let date = try parsedDate(from: rawValue) else {
            throw AppleCalendarToolError.missingStartDate
        }
        return date
    }

    private func parsedDate(from rawValue: String?) throws -> Date? {
        try parsedCalendarDate(from: rawValue)?.date
    }

    private func parsedDateBound(
        from rawValue: String?,
        asUpperBound: Bool
    ) throws -> Date? {
        guard let parsed = try parsedCalendarDate(from: rawValue) else {
            return nil
        }
        guard asUpperBound, parsed.isDateOnly else {
            return parsed.date
        }
        return Calendar.current.date(byAdding: DateComponents(day: 1, second: -1), to: parsed.date)
    }

    private func parsedCalendarDate(from rawValue: String?) throws -> (date: Date, isDateOnly: Bool)? {
        guard let rawValue else {
            return nil
        }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else {
            return nil
        }

        let preciseFormatter = ISO8601DateFormatter()
        preciseFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = preciseFormatter.date(from: trimmed) ?? ISO8601DateFormatter().date(from: trimmed) {
            return (date, false)
        }

        let dateOnlyFormatter = DateFormatter()
        dateOnlyFormatter.calendar = Calendar(identifier: .gregorian)
        dateOnlyFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateOnlyFormatter.timeZone = .current
        dateOnlyFormatter.dateFormat = "yyyy-MM-dd"
        if let date = dateOnlyFormatter.date(from: trimmed) {
            return (date, true)
        }
        throw AppleCalendarToolError.invalidDate(trimmed)
    }

    private func resolvedEndDate(
        startDate: Date,
        endDateString: String?,
        allDay: Bool,
        fallbackEndDate: Date? = nil
    ) throws -> Date {
        if let parsedEndDate = try parsedDate(from: endDateString) {
            guard parsedEndDate > startDate else {
                throw AppleCalendarToolError.invalidDateRange
            }
            return parsedEndDate
        }

        if let fallbackEndDate, fallbackEndDate > startDate {
            return fallbackEndDate
        }
        return startDate.addingTimeInterval(allDay ? 60 * 60 * 24 : 60 * 60)
    }

    private func eventDictionary(_ event: EKEvent) -> [String: Any] {
        [
            "id": event.eventIdentifier ?? "",
            "title": event.title ?? "",
            "notes": event.notes ?? "",
            "calendarID": event.calendar.calendarIdentifier,
            "calendarName": event.calendar.title,
            "startDate": isoDate(event.startDate),
            "endDate": isoDate(event.endDate),
            "location": event.location ?? "",
            "allDay": event.isAllDay
        ]
    }

    private func makeListOutputText(events: [EKEvent], summary: String) -> String {
        guard events.isEmpty == false else {
            return summary
        }

        let lines = events.map { event in
            var segments = [
                "id: \(event.eventIdentifier ?? "")",
                "title: \(event.title ?? "")",
                "calendar: \(event.calendar.title)",
                "start: \(isoDate(event.startDate))",
                "end: \(isoDate(event.endDate))"
            ]
            if let location = normalizedOptionalString(event.location) {
                segments.append("location: \(location)")
            }
            if event.isAllDay {
                segments.append("allDay: yes")
            }
            var line = "- " + segments.joined(separator: " | ")
            if let notes = normalizedOptionalString(event.notes) {
                line += "\n  notes: \(notes)"
            }
            return line
        }

        return ([summary] + lines).joined(separator: "\n")
    }

    private func makeSingleEventOutputText(header: String, event: EKEvent) -> String {
        makeListOutputText(events: [event], summary: header)
    }

    private func normalizedOptionalString(_ rawValue: String?) -> String? {
        guard let rawValue else {
            return nil
        }
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func isoDate(_ date: Date?) -> String {
        guard let date else {
            return ""
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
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
}
#endif

#if canImport(FoundationModels)
struct AppleCalendarTool: Tool {
    let name = AgentToolName.appleCalendar.rawValue
    let description = "Read, create, and update events in Apple Calendar, limited by the app's tool settings."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Action to perform: list, create, or update")
        var action: String
        @Guide(description: "Existing event identifier for update actions")
        var eventID: String?
        @Guide(description: "Event title for create or update")
        var title: String?
        @Guide(description: "Optional event notes")
        var notes: String?
        @Guide(description: "Target calendar identifier")
        var calendarID: String?
        @Guide(description: "Target calendar name")
        var calendarName: String?
        @Guide(description: "Event start date in ISO 8601")
        var startDate: String?
        @Guide(description: "Event end date in ISO 8601")
        var endDate: String?
        @Guide(description: "Optional event location")
        var location: String?
        @Guide(description: "Optional event query for list")
        var query: String?
        @Guide(description: "Whether the event is all day")
        var allDay: Bool?
        @Guide(description: "Include past events in list results")
        var includePast: Bool?
        @Guide(description: "Maximum number of events to return for list")
        var limit: Int?
    }

    func call(arguments: Arguments) async throws -> String {
        let requestObject: [String: Any] = [
            "action": arguments.action,
            "eventID": arguments.eventID ?? NSNull(),
            "title": arguments.title ?? NSNull(),
            "notes": arguments.notes ?? NSNull(),
            "calendarID": arguments.calendarID ?? NSNull(),
            "calendarName": arguments.calendarName ?? NSNull(),
            "startDate": arguments.startDate ?? NSNull(),
            "endDate": arguments.endDate ?? NSNull(),
            "location": arguments.location ?? NSNull(),
            "query": arguments.query ?? NSNull(),
            "allDay": arguments.allDay ?? NSNull(),
            "includePast": arguments.includePast ?? NSNull(),
            "limit": arguments.limit ?? NSNull(),
        ]
        let inputJSON = try JSONSerialization.data(withJSONObject: requestObject, options: [.sortedKeys])
        let toolCallID = try? await bridge.startToolCall(name: name, inputJSON: inputJSON)

        do {
#if canImport(EventKit)
            let result = try await AppleCalendarToolService.shared.execute(
                request: AppleCalendarToolRequest(
                    action: arguments.action,
                    eventID: arguments.eventID,
                    title: arguments.title,
                    notes: arguments.notes,
                    calendarID: arguments.calendarID,
                    calendarName: arguments.calendarName,
                    startDate: arguments.startDate,
                    endDate: arguments.endDate,
                    location: arguments.location,
                    query: arguments.query,
                    allDay: arguments.allDay,
                    includePast: arguments.includePast,
                    limit: arguments.limit
                ),
                configuration: bridge.toolConfiguration
            )
#else
            throw AppleCalendarToolError.unavailable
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
                toolName: .appleCalendar,
                fallbackReason: "Check Calendar permissions and tool settings, then try again.",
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
