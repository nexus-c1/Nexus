import SwiftUI
import SwiftData
import Textual
import OSLog
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

extension ConversationDetailView {
    func displayTitle(for toolName: String) -> String {
        if isReadSkillToolIdentifier(toolName) {
            return AppLocalization.string("Read Skill", default: "Read Skill")
        }

        switch AgentToolName.resolve(toolName) {
        case .currentDateTime:
            return AppLocalization.string("Get current date and time", default: "Get current date and time")
        case .currentLocation:
            return AppLocalization.string("Get current location", default: "Get current location")
        case .deviceStatus:
            return AppLocalization.string("Get device status", default: "Get device status")
        case .memory:
            return AppLocalization.string("Access memory", default: "Access memory")
        case .projectContext:
            return AppLocalization.string("Load project context", default: "Load project context")
        case .workspaceBrowser:
            return AppLocalization.string("Browse workspace", default: "Browse workspace")
        case .workspaceFileLink:
            return AppLocalization.string("Link workspace file", default: "Link workspace file")
        case .renderMarkdownPDF:
            return AppLocalization.string("Render Markdown PDF", default: "Render Markdown PDF")
        case .searchConversation:
            return AppLocalization.string("Search conversation", default: "Search conversation")
        case .conversationContext:
            return AppLocalization.string("Load conversation context", default: "Load conversation context")
        case .renameConversationTitle:
            return AppLocalization.string("Rename conversation", default: "Rename conversation")
        case .webRequest:
            return AppLocalization.string("Make web request", default: "Make web request")
        case .localShellRuntime:
            return AppLocalization.string("Use local shell runtime", default: "Use local shell runtime")
        case .appleReminders:
            return AppLocalization.string("Access Apple Reminders", default: "Access Apple Reminders")
        case .appleCalendar:
            return AppLocalization.string("Access Apple Calendar", default: "Access Apple Calendar")
        case .appleWallet:
            return AppLocalization.string("Manage Apple Wallet passes", default: "Manage Apple Wallet passes")
        case .divingFishMaimai:
            return AppLocalization.string("Use Diving Fish maimai", default: "Use Diving Fish maimai")
        case .listDirectory:
            return AppLocalization.string("List project directory", default: "List project directory")
        case .findFiles:
            return AppLocalization.string("Find project files", default: "Find project files")
        case .findTextInFiles:
            return AppLocalization.string("Search project files", default: "Search project files")
        case .readFile:
            return AppLocalization.string("Read project file", default: "Read project file")
        case .createFolder:
            return AppLocalization.string("Create project folder", default: "Create project folder")
        case .createFile:
            return AppLocalization.string("Create project file", default: "Create project file")
        case .editFile:
            return AppLocalization.string("Edit project file", default: "Edit project file")
        case .replaceString:
            return AppLocalization.string("Replace text in project file", default: "Replace text in project file")
        case .applyPatch:
            return AppLocalization.string("Apply patch to project file", default: "Apply patch to project file")
        case .none:
            return toolName
        }
    }

    func displaySymbolName(for toolName: String) -> String {
        switch AgentToolName.resolve(toolName) {
        case .currentDateTime:
            return "clock"
        case .currentLocation:
            return "location"
        case .deviceStatus:
            return "battery.100"
        case .memory:
            return "brain.head.profile"
        case .projectContext:
            return "folder.badge.questionmark"
        case .workspaceBrowser:
            return "square.grid.2x2"
        case .workspaceFileLink:
            return "link"
        case .renderMarkdownPDF:
            return "doc.richtext"
        case .searchConversation:
            return "magnifyingglass"
        case .conversationContext:
            return "text.bubble"
        case .renameConversationTitle:
            return "pencil"
        case .webRequest:
            return "globe"
        case .localShellRuntime:
            return "terminal"
        case .appleReminders:
            return "checklist"
        case .appleCalendar:
            return "calendar"
        case .appleWallet:
            return "wallet.pass"
        case .divingFishMaimai:
            return "music.note.house"
        case .listDirectory:
            return "folder"
        case .findFiles:
            return "doc.text.magnifyingglass"
        case .findTextInFiles:
            return "text.magnifyingglass"
        case .readFile:
            return "doc.text"
        case .createFolder:
            return "folder.badge.plus"
        case .createFile:
            return "doc.badge.plus"
        case .editFile:
            return "square.and.pencil"
        case .replaceString:
            return "text.cursor"
        case .applyPatch:
            return "wand.and.stars"
        case .none:
            return "hammer"
        }
    }

    func displayStatusLabel(for status: ToolCallStatus) -> String {
        switch status {
        case .running:
            return AppLocalization.string("Running", default: "Running")
        case .completed:
            return AppLocalization.string("Done", default: "Done")
        case .failed:
            return AppLocalization.string("Failed", default: "Failed")
        }
    }

    func displayDetail(for toolCall: ToolCall, result: ToolResult?) -> String {
        if let errorText = result?.errorText,
           errorText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return errorText
        }

        if let resultSummary = result?.resultSummary,
           resultSummary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return resultSummary
        }

        if let requestSummary = summarizeToolInput(toolCall.inputJSON, toolName: toolCall.toolName) {
            return requestSummary
        }

        if toolCall.status == .running {
            return AppLocalization.string("Waiting for result.", default: "Waiting for result.")
        }

        return AppLocalization.string("No summary available.", default: "No summary available.")
    }

    func displayMetrics(for toolCall: ToolCall, result: ToolResult?) -> [AgentToolMetric] {
        if let outputJSON = result?.outputJSON,
           let metrics = parseMetrics(from: outputJSON, toolName: toolCall.toolName),
           metrics.isEmpty == false {
            return metrics
        }

        if let inputMetrics = parseInputMetrics(from: toolCall.inputJSON, toolName: toolCall.toolName),
           inputMetrics.isEmpty == false {
            return inputMetrics
        }

        return []
    }

    func displayLinkedFiles(for toolCall: ToolCall, result: ToolResult?) -> [AgentLinkedFile] {
        guard let outputJSON = result?.outputJSON,
              let dictionary = jsonDictionary(from: outputJSON) else {
            return []
        }

        if AgentToolName.resolve(toolCall.toolName) == .renderMarkdownPDF,
           let attachment = dictionary["attachment"] as? [String: Any],
           let path = attachment["path"] as? String,
           path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
           FileManager.default.fileExists(atPath: path) {
            let rawTitle = (attachment["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = rawTitle.flatMap { $0.isEmpty ? nil : $0 } ?? URL(fileURLWithPath: path).lastPathComponent
            return [
                AgentLinkedFile(
                    id: path,
                    title: title,
                    path: path
                )
            ]
        }

        guard AgentToolName.resolve(toolCall.toolName) == .workspaceFileLink,
              let files = dictionary["files"] as? [[String: Any]] else {
            return []
        }

        return files.compactMap { file in
            guard let path = file["path"] as? String,
                  path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false,
                  FileManager.default.fileExists(atPath: path) else {
                return nil
            }

            let rawTitle = (file["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = rawTitle.isEmpty ? URL(fileURLWithPath: path).lastPathComponent : rawTitle
            return AgentLinkedFile(id: path, title: title, path: path)
        }
    }
}
