import Foundation
import Security
import SwiftData
import SwiftUI
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif
#if canImport(FoundationModels)
import FoundationModels
#endif

enum WatchTurnRole: String, Codable, CaseIterable, Sendable {
    case user
    case assistant
    case system
    case tool
}

enum WatchTurnStatus: String, Codable, CaseIterable, Sendable {
    case pending
    case generating
    case complete
    case interrupted
    case failed
}

enum WatchMessagePartType: String, Codable, CaseIterable, Sendable {
    case text
    case attachment
    case citation
    case toolTrace
    case summary
}

enum WatchBranchType: String, Codable, CaseIterable, Sendable {
    case normal
    case deviceConflict
    case recovery
    case manualFork
    case mergeResult
}

enum WatchPersistenceStorageMode: String, Sendable {
    case cloudKit
    case localPersistent
    case inMemory
}

enum ProjectStorageDomain: String, Codable, CaseIterable, Sendable {
    case managedICloud
    case localWorkspace

    var displayName: String {
        switch self {
        case .managedICloud:
            "Managed iCloud Workspace"
        case .localWorkspace:
            "Local Workspace"
        }
    }
}

enum ModelServiceSource: String, Codable, CaseIterable, Sendable {
    case foundationModels
    case onDeviceModels
    case localModelServer
    case openAICompatibleHTTP

    var displayName: String {
        switch self {
        case .foundationModels:
            "Foundation Models"
        case .onDeviceModels:
            "On-Device Models"
        case .localModelServer:
            "Local Model Server"
        case .openAICompatibleHTTP:
            "OpenAI Compatible HTTP"
        }
    }

    var providerLabel: String {
        switch self {
        case .foundationModels:
            "foundation-models"
        case .onDeviceModels:
            "apple-local-runtime"
        case .localModelServer:
            "external-local-runtime"
        case .openAICompatibleHTTP:
            "openai-compatible-http"
        }
    }
}

extension AgentToolName {
    var displayName: String {
        switch self {
        case .currentDateTime:
            "Current Date & Time"
        case .currentLocation:
            "Current Location"
        case .deviceStatus:
            "Device Status"
        case .memory:
            "Memory"
        case .projectContext:
            "Project Context"
        case .workspaceBrowser:
            "Workspace Browser"
        case .workspaceFileLink:
            "Workspace File Link"
        case .renderMarkdownPDF:
            "Render Markdown PDF"
        case .searchConversation:
            "Search Conversation"
        case .conversationContext:
            "Conversation Context"
        case .renameConversationTitle:
            "Rename Conversation Title"
        case .webRequest:
            "Web Request"
        case .localShellRuntime:
            "Local Shell Runtime"
        case .appleReminders:
            "Apple Reminders"
        case .appleCalendar:
            "Apple Calendar"
        case .appleWallet:
            "Apple Wallet"
        case .divingFishMaimai:
            "Diving Fish maimai"
        case .listDirectory:
            "List Directory"
        case .findFiles:
            "Find Files"
        case .findTextInFiles:
            "Find Text In Files"
        case .readFile:
            "Read File"
        case .createFolder:
            "Create Folder"
        case .createFile:
            "Create File"
        case .editFile:
            "Edit File"
        case .replaceString:
            "Replace String"
        case .applyPatch:
            "Apply Patch"
        }
    }

    var shortDescription: String {
        switch self {
        case .currentDateTime:
            "Adds the current local time."
        case .currentLocation:
            "Lets the assistant reference your current location."
        case .deviceStatus:
            "Lets the assistant reference device state."
        case .memory:
            "Lets the assistant reference durable memory."
        case .projectContext:
            "Lets the assistant reference the attached project."
        case .workspaceBrowser:
            "Lets the assistant reference workspace structure."
        case .workspaceFileLink:
            "Lets the assistant refer to local files."
        case .renderMarkdownPDF:
            "Lets the assistant render Markdown files into PDFs."
        case .searchConversation:
            "Lets the assistant reference chat search."
        case .conversationContext:
            "Lets the assistant reference recent transcript context."
        case .renameConversationTitle:
            "Lets the assistant suggest a better title."
        case .webRequest:
            "Lets the assistant reference web fetches."
        case .localShellRuntime:
            "Lets the assistant run local shell commands."
        case .appleReminders:
            "Lets the assistant reference reminders."
        case .appleCalendar:
            "Lets the assistant reference calendars."
        case .appleWallet:
            "Lets the assistant reference wallet passes."
        case .divingFishMaimai:
            "Lets the assistant reference maimai account data."
        case .listDirectory:
            "Lets the assistant list project folders."
        case .findFiles:
            "Lets the assistant search project files."
        case .findTextInFiles:
            "Lets the assistant search text in project files."
        case .readFile:
            "Lets the assistant read project files."
        case .createFolder:
            "Lets the assistant create project folders."
        case .createFile:
            "Lets the assistant create project files."
        case .editFile:
            "Lets the assistant edit project files."
        case .replaceString:
            "Lets the assistant replace text in project files."
        case .applyPatch:
            "Lets the assistant patch project files."
        }
    }
}

struct WatchICloudRuntimeStatus: Sendable {
    let containerIdentifier: String?
    let isCloudKitRuntimeEnabled: Bool
    let storageMode: WatchPersistenceStorageMode
}

enum WatchAppLocalization {
    static let thinkingPlaceholderToken = "__nexus_assistant_pending__"
    static let defaultConversationTitle = "New Conversation"
    static let defaultPrimaryBranchName = "Main"
    static let generationFailedLabel = "Generation failed."
    static let defaultSystemPrompt = "You are Nexus on Apple Watch. Keep responses concise, useful, and formatted for a very small screen."

    static func isThinkingPlaceholderText(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines) == thinkingPlaceholderToken
    }
}

enum WatchAppDevice {
    private static let serviceName = "com.ibeyondnav.NexusClientSoftware.watch"
    private static let accountName = "nexus-device-id"

    static let currentID: String = loadOrCreateDeviceID()

    private static func loadOrCreateDeviceID() -> String {
        if let existing = loadDeviceID() {
            return existing
        }

        let newID = UUID().uuidString.lowercased()
        saveDeviceID(newID)
        return newID
    }

    private static func loadDeviceID() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard
            status == errSecSuccess,
            let data = result as? Data,
            let string = String(data: data, encoding: .utf8),
            string.isEmpty == false
        else {
            return nil
        }
        return string
    }

    private static func saveDeviceID(_ deviceID: String) {
        let data = Data(deviceID.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: accountName
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var insertQuery = query
            insertQuery[kSecValueData as String] = data
            SecItemAdd(insertQuery as CFDictionary, nil)
        }
    }
}
