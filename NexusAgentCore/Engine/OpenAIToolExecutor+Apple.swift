import Foundation

extension LocalConversationEngine {
    func executeAppleTool(
        _ toolName: AgentToolName,
        arguments dictionary: [String: Any],
        bridge: AppToolBridge
    ) async throws -> String {
        switch toolName {
        case .appleReminders:
            return try await AppleRemindersTool(bridge: bridge).call(
                arguments: .init(
                    action: dictionary["action"] as? String ?? "",
                    reminderID: dictionary["reminderID"] as? String ?? dictionary["reminder_id"] as? String,
                    title: dictionary["title"] as? String,
                    notes: dictionary["notes"] as? String,
                    listID: dictionary["listID"] as? String ?? dictionary["list_id"] as? String,
                    listName: dictionary["listName"] as? String ?? dictionary["list_name"] as? String,
                    dueDate: dictionary["dueDate"] as? String ?? dictionary["due_date"] as? String,
                    priority: dictionary["priority"] as? Int,
                    includeCompleted: dictionary["includeCompleted"] as? Bool ?? dictionary["include_completed"] as? Bool,
                    completed: dictionary["completed"] as? Bool,
                    limit: dictionary["limit"] as? Int,
                    query: dictionary["query"] as? String
                )
            )
        case .appleCalendar:
            return try await AppleCalendarTool(bridge: bridge).call(
                arguments: .init(
                    action: dictionary["action"] as? String ?? "",
                    eventID: dictionary["eventID"] as? String ?? dictionary["event_id"] as? String,
                    title: dictionary["title"] as? String,
                    notes: dictionary["notes"] as? String,
                    calendarID: dictionary["calendarID"] as? String ?? dictionary["calendar_id"] as? String,
                    calendarName: dictionary["calendarName"] as? String ?? dictionary["calendar_name"] as? String,
                    startDate: dictionary["startDate"] as? String ?? dictionary["start_date"] as? String,
                    endDate: dictionary["endDate"] as? String ?? dictionary["end_date"] as? String,
                    location: dictionary["location"] as? String,
                    query: dictionary["query"] as? String,
                    allDay: dictionary["allDay"] as? Bool ?? dictionary["all_day"] as? Bool,
                    includePast: dictionary["includePast"] as? Bool ?? dictionary["include_past"] as? Bool,
                    limit: dictionary["limit"] as? Int
                )
            )
        case .appleWallet:
            return try await AppleWalletPassTool(bridge: bridge).call(
                arguments: .init(
                    action: dictionary["action"] as? String ?? "",
                    passID: dictionary["passID"] as? String ?? dictionary["pass_id"] as? String,
                    templateID: dictionary["templateID"] as? String ?? dictionary["template_id"] as? String,
                    title: dictionary["title"] as? String,
                    subtitle: dictionary["subtitle"] as? String,
                    content: dictionary["content"] as? String,
                    auxiliaryText: dictionary["auxiliaryText"] as? String ?? dictionary["auxiliary_text"] as? String,
                    backContent: dictionary["backContent"] as? String ?? dictionary["back_content"] as? String,
                    qrCodeMessage: dictionary["qrCodeMessage"] as? String ?? dictionary["qr_code_message"] as? String,
                    barcodeFormat: dictionary["barcodeFormat"] as? String ?? dictionary["barcode_format"] as? String,
                    backgroundColorHex: dictionary["backgroundColorHex"] as? String ?? dictionary["background_color_hex"] as? String,
                    foregroundColorHex: dictionary["foregroundColorHex"] as? String ?? dictionary["foreground_color_hex"] as? String,
                    labelColorHex: dictionary["labelColorHex"] as? String ?? dictionary["label_color_hex"] as? String,
                    expirationDate: dictionary["expirationDate"] as? String ?? dictionary["expiration_date"] as? String,
                    relevantDate: dictionary["relevantDate"] as? String ?? dictionary["relevant_date"] as? String,
                    sharingProhibited: dictionary["sharingProhibited"] as? Bool ?? dictionary["sharing_prohibited"] as? Bool
                )
            )
        default:
            throw ModelServiceError.httpFailure(0, "Unsupported Apple tool: \(toolName.rawValue)")
        }
    }
}
