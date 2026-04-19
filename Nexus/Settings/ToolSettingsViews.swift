import SwiftUI
import SwiftData
#if canImport(EventKit)
import EventKit
#endif
import UniformTypeIdentifiers

func defaultToolEnabledValue(_ toolName: AgentToolName) -> Bool {
    switch toolName {
    case .currentDateTime, .projectContext, .conversationContext, .renameConversationTitle:
        true
    case .currentLocation, .deviceStatus, .memory, .workspaceBrowser, .workspaceFileLink, .renderMarkdownPDF, .searchConversation, .webRequest, .localShellRuntime, .appleReminders, .appleCalendar, .appleWallet, .divingFishMaimai, .listDirectory, .findFiles, .findTextInFiles, .readFile, .createFolder, .createFile, .editFile, .replaceString, .applyPatch:
        false
    }
}

extension AgentToolName {
    var displayName: String {
        switch self {
        case .currentDateTime:
            AppLocalization.string("Current Date & Time", default: "Current Date & Time")
        case .currentLocation:
            AppLocalization.string("Current Location", default: "Current Location")
        case .deviceStatus:
            AppLocalization.string("Device Status", default: "Device Status")
        case .memory:
            AppLocalization.string("Memory", default: "Memory")
        case .projectContext:
            AppLocalization.string("Project Context", default: "Project Context")
        case .workspaceBrowser:
            AppLocalization.string("Workspace Browser", default: "Workspace Browser")
        case .workspaceFileLink:
            AppLocalization.string("Workspace File Link", default: "Workspace File Link")
        case .renderMarkdownPDF:
            AppLocalization.string("Render Markdown PDF", default: "Render Markdown PDF")
        case .searchConversation:
            AppLocalization.string("Search Conversation", default: "Search Conversation")
        case .conversationContext:
            AppLocalization.string("Conversation Context", default: "Conversation Context")
        case .renameConversationTitle:
            AppLocalization.string("Rename Conversation Title", default: "Rename Conversation Title")
        case .webRequest:
            AppLocalization.string("Web Request", default: "Web Request")
        case .localShellRuntime:
            AppLocalization.string("Local Shell Runtime", default: "Local Shell Runtime")
        case .appleReminders:
            AppLocalization.string("Apple Reminders", default: "Apple Reminders")
        case .appleCalendar:
            AppLocalization.string("Apple Calendar", default: "Apple Calendar")
        case .appleWallet:
            AppLocalization.string("Apple Wallet", default: "Apple Wallet")
        case .divingFishMaimai:
            AppLocalization.string("Diving Fish maimai", default: "Diving Fish maimai")
        case .listDirectory:
            AppLocalization.string("List Directory", default: "List Directory")
        case .findFiles:
            AppLocalization.string("Find Files", default: "Find Files")
        case .findTextInFiles:
            AppLocalization.string("Find Text In Files", default: "Find Text In Files")
        case .readFile:
            AppLocalization.string("Read File", default: "Read File")
        case .createFolder:
            AppLocalization.string("Create Folder", default: "Create Folder")
        case .createFile:
            AppLocalization.string("Create File", default: "Create File")
        case .editFile:
            AppLocalization.string("Edit File", default: "Edit File")
        case .replaceString:
            AppLocalization.string("Replace String", default: "Replace String")
        case .applyPatch:
            AppLocalization.string("Apply Patch", default: "Apply Patch")
        }
    }

    var shortDescription: String {
        switch self {
        case .currentDateTime:
            AppLocalization.string("Returns the current local date and time.", default: "Returns the current local date and time.")
        case .currentLocation:
            AppLocalization.string("Returns the user's current geographic coordinates and accuracy.", default: "Returns the user's current geographic coordinates and accuracy.")
        case .deviceStatus:
            AppLocalization.string("Reads battery, thermal, and other device state.", default: "Reads battery, thermal, and other device state.")
        case .memory:
            AppLocalization.string("Reads or edits markdown memory files for the system or current project.", default: "Reads or edits markdown memory files for the system or current project.")
        case .projectContext:
            AppLocalization.string("Returns the current project's status, summary, files, and linked conversations.", default: "Returns the current project's status, summary, files, and linked conversations.")
        case .workspaceBrowser:
            AppLocalization.string("Lists projects and conversations or opens a specific project or conversation snapshot from elsewhere in the workspace.", default: "Lists projects and conversations or opens a specific project or conversation snapshot from elsewhere in the workspace.")
        case .workspaceFileLink:
            AppLocalization.string("Creates a compact open-file widget for a valid local file path.", default: "Creates a compact open-file widget for a valid local file path.")
        case .renderMarkdownPDF:
            AppLocalization.string("Renders Markdown from inline text or a project file into a PDF in the active project's workspace.", default: "Renders Markdown from inline text or a project file into a PDF in the active project's workspace.")
        case .searchConversation:
            AppLocalization.string("Finds matching text in the active chat transcript.", default: "Finds matching text in the active chat transcript.")
        case .conversationContext:
            AppLocalization.string("Returns recent conversation context and counts.", default: "Returns recent conversation context and counts.")
        case .renameConversationTitle:
            AppLocalization.string("Renames the current conversation.", default: "Renames the current conversation.")
        case .webRequest:
            AppLocalization.string("Makes a simple HTTP request and returns text.", default: "Makes a simple HTTP request and returns text.")
        case .localShellRuntime:
            AppLocalization.string("Runs local shell commands, tracks async output, and keeps shell sessions.", default: "Runs local shell commands, tracks async output, and keeps shell sessions.")
        case .appleReminders:
            AppLocalization.string("Reads and optionally updates reminders from allowed Apple Reminders lists.", default: "Reads and optionally updates reminders from allowed Apple Reminders lists.")
        case .appleCalendar:
            AppLocalization.string("Reads and optionally updates events from allowed Apple Calendar calendars.", default: "Reads and optionally updates events from allowed Apple Calendar calendars.")
        case .appleWallet:
            AppLocalization.string("Creates and manages signed Apple Wallet passes from allowed templates.", default: "Creates and manages signed Apple Wallet passes from allowed templates.")
        case .divingFishMaimai:
            AppLocalization.string("Checks saved maimai account data and public player summaries from Diving Fish.", default: "Checks saved maimai account data and public player summaries from Diving Fish.")
        case .listDirectory:
            AppLocalization.string("Lists files and folders in the active project's workspace.", default: "Lists files and folders in the active project's workspace.")
        case .findFiles:
            AppLocalization.string("Searches for files in the active project's workspace by glob-like pattern.", default: "Searches for files in the active project's workspace by glob-like pattern.")
        case .findTextInFiles:
            AppLocalization.string("Searches file contents in the active project's workspace.", default: "Searches file contents in the active project's workspace.")
        case .readFile:
            AppLocalization.string("Reads a text file from the active project's workspace.", default: "Reads a text file from the active project's workspace.")
        case .createFolder:
            AppLocalization.string("Creates folders in the active project's workspace.", default: "Creates folders in the active project's workspace.")
        case .createFile:
            AppLocalization.string("Creates a new file in the active project's workspace.", default: "Creates a new file in the active project's workspace.")
        case .editFile:
            AppLocalization.string("Overwrites an existing file in the active project's workspace.", default: "Overwrites an existing file in the active project's workspace.")
        case .replaceString:
            AppLocalization.string("Replaces specific text inside a file in the active project's workspace.", default: "Replaces specific text inside a file in the active project's workspace.")
        case .applyPatch:
            AppLocalization.string("Applies a unified diff patch to a single file in the active project's workspace.", default: "Applies a unified diff patch to a single file in the active project's workspace.")
        }
    }

    var longDescription: String {
        switch self {
        case .currentDateTime:
            AppLocalization.string("Use this when the answer depends on the current local date or time.", default: "Use this when the answer depends on the current local date or time.")
        case .currentLocation:
            AppLocalization.string("Use this when the answer depends on the user's current geographic location from Core Location.", default: "Use this when the answer depends on the user's current geographic location from Core Location.")
        case .deviceStatus:
            AppLocalization.string("Use this when the answer depends on live device conditions like battery level, thermal state, low power mode, or available audio volume information.", default: "Use this when the answer depends on live device conditions like battery level, thermal state, low power mode, or available audio volume information.")
        case .memory:
            AppLocalization.string("Use this to inspect or update durable markdown memory. System memory is shared across conversations, while project memory is specific to the active project. Isolated projects cannot access system memory.", default: "Use this to inspect or update durable markdown memory. System memory is shared across conversations, while project memory is specific to the active project. Isolated projects cannot access system memory.")
        case .projectContext:
            AppLocalization.string("Use this to inspect the active conversation's current project attachment, workspace summary, file snapshot, and related project conversations.", default: "Use this to inspect the active conversation's current project attachment, workspace summary, file snapshot, and related project conversations.")
        case .workspaceBrowser:
            AppLocalization.string("Use this to browse other projects and conversations across the app, including listing them, sorting them, and opening a specific project or conversation snapshot.", default: "Use this to browse other projects and conversations across the app, including listing them, sorting them, and opening a specific project or conversation snapshot.")
        case .workspaceFileLink:
            AppLocalization.string("Use this after creating or modifying a file when you want Nexus to surface a direct open-file widget for the user.", default: "Use this after creating or modifying a file when you want Nexus to surface a direct open-file widget for the user.")
        case .renderMarkdownPDF:
            AppLocalization.string("Use this when the user wants a polished PDF rendered from Markdown. The tool can render inline Markdown content directly or load a project-relative Markdown file so local linked images can be embedded in the PDF output.", default: "Use this when the user wants a polished PDF rendered from Markdown. The tool can render inline Markdown content directly or load a project-relative Markdown file so local linked images can be embedded in the PDF output.")
        case .searchConversation:
            AppLocalization.string("Use this to search the active conversation transcript for exact text or short phrases and return a limited set of matches.", default: "Use this to search the active conversation transcript for exact text or short phrases and return a limited set of matches.")
        case .conversationContext:
            AppLocalization.string("Use this to retrieve recent turns and quick counts from the active conversation when the model needs more local chat context.", default: "Use this to retrieve recent turns and quick counts from the active conversation when the model needs more local chat context.")
        case .renameConversationTitle:
            AppLocalization.string("Use this to replace the current conversation title with a concise better title.", default: "Use this to replace the current conversation title with a concise better title.")
        case .webRequest:
            AppLocalization.string("Use this to make a lightweight HTTP request and inspect the response body without leaving the app.", default: "Use this to make a lightweight HTTP request and inspect the response body without leaving the app.")
        case .localShellRuntime:
            AppLocalization.string("Use this on macOS to start local shell commands, inspect async output snapshots, list shell sessions, or stop a running command.", default: "Use this on macOS to start local shell commands, inspect async output snapshots, list shell sessions, or stop a running command.")
        case .appleReminders:
            AppLocalization.string("Use this to search, create, or update Apple Reminders items inside the lists allowed by tool settings. Write actions are blocked when access mode is read-only.", default: "Use this to search, create, or update Apple Reminders items inside the lists allowed by tool settings. Write actions are blocked when access mode is read-only.")
        case .appleCalendar:
            AppLocalization.string("Use this to search, create, or update Apple Calendar events inside the calendars allowed by tool settings. Write actions are blocked when access mode is read-only.", default: "Use this to search, create, or update Apple Calendar events inside the calendars allowed by tool settings. Write actions are blocked when access mode is read-only.")
        case .appleWallet:
            AppLocalization.string("Use this to create, update, export, or delete Apple Wallet passes from the templates allowed by tool settings. Write actions are blocked when access mode is read-only.", default: "Use this to create, update, export, or delete Apple Wallet passes from the templates allowed by tool settings. Write actions are blocked when access mode is read-only.")
        case .divingFishMaimai:
            AppLocalization.string("Use this to verify a saved Diving Fish maimai account, read the signed-in profile, fetch the signed-in record list, or query public player summary data.", default: "Use this to verify a saved Diving Fish maimai account, read the signed-in profile, fetch the signed-in record list, or query public player summary data.")
        case .listDirectory:
            AppLocalization.string("Use this to inspect the active project's folder structure without switching away from the current conversation. Returned paths stay scoped to the current project root.", default: "Use this to inspect the active project's folder structure without switching away from the current conversation. Returned paths stay scoped to the current project root.")
        case .findFiles:
            AppLocalization.string("Use this to locate files in the active project by filename or glob-like pattern. Results are limited to the current project's folder.", default: "Use this to locate files in the active project by filename or glob-like pattern. Results are limited to the current project's folder.")
        case .findTextInFiles:
            AppLocalization.string("Use this to search for plain text inside files in the active project. Searches are scoped to the current project's folder.", default: "Use this to search for plain text inside files in the active project. Searches are scoped to the current project's folder.")
        case .readFile:
            AppLocalization.string("Use this to read text files from the active project with line numbers and optional offsets.", default: "Use this to read text files from the active project with line numbers and optional offsets.")
        case .createFolder:
            AppLocalization.string("Use this to create folders inside the active project's workspace.", default: "Use this to create folders inside the active project's workspace.")
        case .createFile:
            AppLocalization.string("Use this to create a brand-new text file inside the active project's workspace. It fails if the file already exists.", default: "Use this to create a brand-new text file inside the active project's workspace. It fails if the file already exists.")
        case .editFile:
            AppLocalization.string("Use this to overwrite the full contents of an existing text file in the active project.", default: "Use this to overwrite the full contents of an existing text file in the active project.")
        case .replaceString:
            AppLocalization.string("Use this to replace one or more exact string matches inside an existing text file in the active project.", default: "Use this to replace one or more exact string matches inside an existing text file in the active project.")
        case .applyPatch:
            AppLocalization.string("Use this to apply unified diff hunks to a single existing text file in the active project.", default: "Use this to apply unified diff hunks to a single existing text file in the active project.")
        }
    }

    var hasAdjustableSettings: Bool {
        switch self {
        case .deviceStatus, .memory, .projectContext, .workspaceBrowser, .workspaceFileLink, .renderMarkdownPDF, .searchConversation, .conversationContext, .webRequest, .localShellRuntime, .appleReminders, .appleCalendar, .appleWallet, .divingFishMaimai, .listDirectory, .findFiles, .findTextInFiles, .readFile, .createFolder, .createFile, .editFile, .replaceString, .applyPatch:
            true
        case .currentDateTime, .currentLocation, .renameConversationTitle:
            false
        }
    }
}
