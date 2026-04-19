import Foundation
#if canImport(EventKit)
import EventKit
#endif

public enum AgentToolName: String, CaseIterable, Sendable, Identifiable {
    case currentDateTime
    case currentLocation
    case deviceStatus
    case memory
    case projectContext
    case workspaceBrowser
    case workspaceFileLink
    case renderMarkdownPDF = "render_markdown_pdf"
    case searchConversation
    case conversationContext
    case renameConversationTitle
    case webRequest
    case localShellRuntime
    case appleReminders
    case appleCalendar
    case appleWallet
    case divingFishMaimai
    case listDirectory = "list_directory"
    case findFiles = "find_files"
    case findTextInFiles = "find_text_in_files"
    case readFile = "read_file"
    case createFolder = "create_folder"
    case createFile = "create_file"
    case editFile = "edit_file"
    case replaceString = "replace_string"
    case applyPatch = "apply_patch"
}

public extension AgentToolName {
    var id: String { rawValue }

    static func resolve(_ rawValue: String) -> AgentToolName? {
        let normalized = normalizedToolIdentifier(rawValue)
        return allCases.first { normalizedToolIdentifier($0.rawValue) == normalized }
    }

    var isSupportedOnCurrentPlatform: Bool {
        switch self {
        case .currentLocation:
#if os(macOS)
            false
#else
            true
#endif
        case .localShellRuntime:
            true
        case .appleReminders:
#if canImport(EventKit)
            true
#else
            false
#endif
        case .appleCalendar:
#if canImport(EventKit)
            true
#else
            false
#endif
        case .appleWallet:
            true
        case .divingFishMaimai:
            true
        case .listDirectory,
                .findFiles,
                .findTextInFiles,
                .readFile,
                .renderMarkdownPDF,
                .createFolder,
                .createFile,
                .editFile,
                .replaceString,
                .applyPatch:
            true
        default:
            true
        }
    }
}

public func normalizedToolIdentifier(_ rawValue: String) -> String {
    let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.isEmpty == false else {
        return ""
    }

    let snakeCased = trimmed.unicodeScalars.reduce(into: "") { partialResult, scalar in
        if CharacterSet.uppercaseLetters.contains(scalar) {
            if partialResult.isEmpty == false {
                partialResult.append("_")
            }
            partialResult.append(String(scalar).lowercased())
        } else {
            partialResult.append(String(scalar))
        }
    }

    return snakeCased
        .lowercased()
        .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "", options: .regularExpression)
}
