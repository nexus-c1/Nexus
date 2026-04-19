import AppIntents
import Foundation
import SwiftData

enum ShortcutToolAccessMode: String, AppEnum {
    case appDefault
    case noTools
    case readOnlyTools
    case standardTools

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "Tool Access")
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .appDefault: "App Default",
        .noTools: "No Tools",
        .readOnlyTools: "Read-Only Tools",
        .standardTools: "Standard Tools"
    ]

    var conversationMode: ConversationToolAccessMode? {
        switch self {
        case .appDefault:
            nil
        case .noTools:
            .disabled
        case .readOnlyTools:
            .readOnly
        case .standardTools:
            .standard
        }
    }
}

struct OpenNexusConversationIntent: OpenIntent {
    static var title: LocalizedStringResource = "Open Conversation"
    static var description = IntentDescription("Open a Nexus conversation.")

    @Parameter(title: "Conversation")
    var target: NexusConversationEntity

    @Parameter(title: "Initial Message")
    var initialMessage: String?

    init() {}

    init(target: NexusConversationEntity, initialMessage: String? = nil) {
        self.target = target
        self.initialMessage = initialMessage
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
extension OpenNexusConversationIntent: TargetContentProvidingIntent {}
#endif

struct OpenNexusProjectIntent: OpenIntent {
    static var title: LocalizedStringResource = "Open Project"
    static var description = IntentDescription("Open a Nexus project.")

    @Parameter(title: "Project")
    var target: NexusProjectEntity

    init() {}

    init(target: NexusProjectEntity) {
        self.target = target
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
extension OpenNexusProjectIntent: TargetContentProvidingIntent {}
#endif

struct StartNexusConversationIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Conversation"
    static var description = IntentDescription("Start a Nexus conversation.")
    static var openAppWhenRun = true
    static var parameterSummary: some ParameterSummary {
        Summary("Start a conversation in \(\.$project) with \(\.$message)")
    }

    @Parameter(title: "Message")
    var message: String

    @Parameter(title: "Project")
    var project: NexusProjectEntity?

    @Parameter(title: "Tool Access", default: .appDefault)
    var toolAccess: ShortcutToolAccessMode

    @Parameter(title: "Tool Call Limit", default: 50)
    var toolCallLimit: Int

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let store = SwiftDataConversationStore(
            modelContext: PersistenceController.sharedModelContainer.mainContext,
            deviceID: AppDevice.currentID
        )
        let conversation = try store.createConversation(
            projectID: project?.id,
            toolAccessMode: toolAccess.conversationMode,
            toolCallLimit: Self.resolvedToolCallLimit(toolCallLimit)
        )

        return .result(
            opensIntent: OpenNexusConversationIntent(
                target: try NexusAppIntentSupport.conversationEntity(id: conversation.id),
                initialMessage: trimmedMessage.isEmpty ? nil : trimmedMessage
            )
        )
    }

    static func resolvedToolCallLimit(_ rawValue: Int) -> Int? {
        let clampedValue = max(min(rawValue, LocalConversationEngine.softToolCallLimit), 0)
        return clampedValue == 0 ? nil : clampedValue
    }
}

struct ContinueNexusConversationIntent: AppIntent {
    static var title: LocalizedStringResource = "Continue Conversation"
    static var description = IntentDescription("Continue an existing Nexus conversation.")
    static var openAppWhenRun = true
    static var parameterSummary: some ParameterSummary {
        Summary("Continue \(\.$conversation) with \(\.$message)")
    }

    @Parameter(title: "Conversation")
    var conversation: NexusConversationEntity

    @Parameter(title: "Message")
    var message: String?

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        let trimmedMessage = message?.trimmingCharacters(in: .whitespacesAndNewlines)
        return .result(
            opensIntent: OpenNexusConversationIntent(
                target: try NexusAppIntentSupport.conversationEntity(id: conversation.id),
                initialMessage: trimmedMessage?.isEmpty == false ? trimmedMessage : nil
            )
        )
    }
}

struct OpenLatestNexusConversationIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Latest Conversation"
    static var description = IntentDescription("Open the most recently updated Nexus conversation.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenNexusConversationIntent(target: try NexusAppIntentSupport.latestConversationEntity()))
    }
}

struct ContinueLatestNexusConversationIntent: AppIntent {
    static var title: LocalizedStringResource = "Continue Latest Conversation"
    static var description = IntentDescription("Continue your latest Nexus conversation with a message.")
    static var openAppWhenRun = true
    static var parameterSummary: some ParameterSummary {
        Summary("Continue my latest conversation with \(\.$message)")
    }

    @Parameter(title: "Message")
    var message: String

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        let conversation = try NexusAppIntentSupport.latestConversationEntity()
        let trimmedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines)
        return .result(
            opensIntent: OpenNexusConversationIntent(
                target: conversation,
                initialMessage: trimmedMessage.isEmpty ? nil : trimmedMessage
            )
        )
    }
}

struct FindNexusConversationIntent: AppIntent {
    static var title: LocalizedStringResource = "Find Conversation"
    static var description = IntentDescription("Find and open a Nexus conversation by title or project.")
    static var openAppWhenRun = true
    static var parameterSummary: some ParameterSummary {
        Summary("Find a conversation matching \(\.$search)")
    }

    @Parameter(title: "Search")
    var search: String

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        let normalized = NexusAppIntentSupport.normalizedQuery(search)
        let entity = normalized.isEmpty
            ? try NexusAppIntentSupport.latestConversationEntity()
            : try NexusAppIntentSupport.bestMatchingConversationEntity(query: normalized)
        return .result(opensIntent: OpenNexusConversationIntent(target: entity))
    }
}

struct OpenNewNexusConversationIntent: AppIntent {
    static var title: LocalizedStringResource = "Open New Conversation"
    static var description = IntentDescription("Create and open a new conversation in Nexus.")
    static var openAppWhenRun = true
    static var parameterSummary: some ParameterSummary {
        Summary("Open a new conversation in \(\.$project)")
    }

    @Parameter(title: "Project")
    var project: NexusProjectEntity?

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        let store = SwiftDataConversationStore(
            modelContext: PersistenceController.sharedModelContainer.mainContext,
            deviceID: AppDevice.currentID
        )
        let conversation = try store.createConversation(projectID: project?.id)
        return .result(
            opensIntent: OpenNexusConversationIntent(
                target: try NexusAppIntentSupport.conversationEntity(id: conversation.id)
            )
        )
    }
}

struct CreateNexusProjectIntent: AppIntent {
    static var title: LocalizedStringResource = "Create Project"
    static var description = IntentDescription("Create a new Nexus project.")
    static var openAppWhenRun = true
    static var parameterSummary: some ParameterSummary {
        Summary("Create a project named \(\.$title)")
    }

    @Parameter(title: "Title")
    var title: String

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedTitle.isEmpty == false else {
            throw NexusIntentError.emptyProjectTitle
        }

        let store = SwiftDataConversationStore(
            modelContext: PersistenceController.sharedModelContainer.mainContext,
            deviceID: AppDevice.currentID
        )
        let project = try store.createProject(title: trimmedTitle)
        return .result(opensIntent: OpenNexusProjectIntent(target: try NexusAppIntentSupport.projectEntity(id: project.id)))
    }
}

struct OpenLatestNexusProjectIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Latest Project"
    static var description = IntentDescription("Open the most recently updated Nexus project.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenNexusProjectIntent(target: try NexusAppIntentSupport.latestProjectEntity()))
    }
}

struct FindNexusProjectIntent: AppIntent {
    static var title: LocalizedStringResource = "Find Project"
    static var description = IntentDescription("Find and open a Nexus project by name or workspace path.")
    static var openAppWhenRun = true
    static var parameterSummary: some ParameterSummary {
        Summary("Find a project matching \(\.$search)")
    }

    @Parameter(title: "Search")
    var search: String

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        let normalized = NexusAppIntentSupport.normalizedQuery(search)
        let entity = normalized.isEmpty
            ? try NexusAppIntentSupport.latestProjectEntity()
            : try NexusAppIntentSupport.bestMatchingProjectEntity(query: normalized)
        return .result(opensIntent: OpenNexusProjectIntent(target: entity))
    }
}

struct OpenLatestNexusConversationInProjectIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Latest Conversation in Project"
    static var description = IntentDescription("Open the latest conversation for a specific Nexus project.")
    static var openAppWhenRun = true
    static var parameterSummary: some ParameterSummary {
        Summary("Open the latest conversation in \(\.$project)")
    }

    @Parameter(title: "Project")
    var project: NexusProjectEntity

    @MainActor
    func perform() async throws -> some IntentResult & OpensIntent {
        let entity = try NexusAppIntentSupport.latestConversationEntity(projectID: project.id)
        return .result(opensIntent: OpenNexusConversationIntent(target: entity))
    }
}

struct RenameNexusConversationIntent: AppIntent {
    static var title: LocalizedStringResource = "Rename Conversation"
    static var description = IntentDescription("Rename a Nexus conversation.")
    static var parameterSummary: some ParameterSummary {
        Summary("Rename \(\.$conversation) to \(\.$title)")
    }

    @Parameter(title: "Conversation")
    var conversation: NexusConversationEntity

    @Parameter(title: "New Title")
    var title: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let modelContext = PersistenceController.sharedModelContainer.mainContext
        let conversationRecord = try NexusAppIntentSupport.fetchConversation(id: conversation.id)
        try ConversationTitleService(modelContext: modelContext).renameConversation(conversationRecord, to: title)
        return .result(dialog: IntentDialog("Renamed \(conversationRecord.title)."))
    }
}

struct SetPinnedNexusConversationIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Conversation Pin"
    static var description = IntentDescription("Pin or unpin a Nexus conversation.")
    static var parameterSummary: some ParameterSummary {
        Summary("Set pin status for \(\.$conversation) to \(\.$pinned)")
    }

    @Parameter(title: "Conversation")
    var conversation: NexusConversationEntity

    @Parameter(title: "Pinned", default: true)
    var pinned: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let modelContext = PersistenceController.sharedModelContainer.mainContext
        let conversationRecord = try NexusAppIntentSupport.fetchConversation(id: conversation.id)
        conversationRecord.pinned = pinned
        conversationRecord.updatedAt = .now
        try modelContext.save()
        let action = pinned ? "Pinned" : "Unpinned"
        return .result(dialog: IntentDialog("\(action) \(conversationRecord.title)."))
    }
}

struct ArchiveNexusConversationIntent: AppIntent {
    static var title: LocalizedStringResource = "Archive Conversation"
    static var description = IntentDescription("Archive a Nexus conversation.")
    static var parameterSummary: some ParameterSummary {
        Summary("Archive \(\.$conversation)")
    }

    @Parameter(title: "Conversation")
    var conversation: NexusConversationEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let modelContext = PersistenceController.sharedModelContainer.mainContext
        let conversationRecord = try NexusAppIntentSupport.fetchConversation(id: conversation.id)
        conversationRecord.archived = true
        conversationRecord.updatedAt = .now
        try modelContext.save()
        return .result(dialog: IntentDialog("Archived \(conversationRecord.title)."))
    }
}

struct UnarchiveNexusConversationIntent: AppIntent {
    static var title: LocalizedStringResource = "Unarchive Conversation"
    static var description = IntentDescription("Restore an archived Nexus conversation.")
    static var parameterSummary: some ParameterSummary {
        Summary("Unarchive \(\.$conversation)")
    }

    @Parameter(title: "Conversation")
    var conversation: NexusConversationEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let modelContext = PersistenceController.sharedModelContainer.mainContext
        let conversationRecord = try NexusAppIntentSupport.fetchConversation(id: conversation.id)
        conversationRecord.archived = false
        conversationRecord.updatedAt = .now
        try modelContext.save()
        return .result(dialog: IntentDialog("Restored \(conversationRecord.title)."))
    }
}

struct MoveNexusConversationToProjectIntent: AppIntent {
    static var title: LocalizedStringResource = "Move Conversation to Project"
    static var description = IntentDescription("Assign or remove a project for a Nexus conversation.")
    static var parameterSummary: some ParameterSummary {
        Summary("Move \(\.$conversation) to \(\.$project)")
    }

    @Parameter(title: "Conversation")
    var conversation: NexusConversationEntity

    @Parameter(title: "Project")
    var project: NexusProjectEntity?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let modelContext = PersistenceController.sharedModelContainer.mainContext
        let conversationRecord = try NexusAppIntentSupport.fetchConversation(id: conversation.id)
        if let project {
            _ = try NexusAppIntentSupport.fetchProject(id: project.id)
            conversationRecord.projectID = project.id
        } else {
            conversationRecord.projectID = nil
        }
        conversationRecord.updatedAt = .now
        try modelContext.save()
        let destination = project?.title ?? "no project"
        return .result(dialog: IntentDialog("Moved \(conversationRecord.title) to \(destination)."))
    }
}

struct SetNexusConversationToolAccessIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Tool Access"
    static var description = IntentDescription("Set the tool access mode for a Nexus conversation.")
    static var parameterSummary: some ParameterSummary {
        Summary("Set tool access for \(\.$conversation) to \(\.$toolAccess)")
    }

    @Parameter(title: "Conversation")
    var conversation: NexusConversationEntity

    @Parameter(title: "Tool Access")
    var toolAccess: ShortcutToolAccessMode

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let modelContext = PersistenceController.sharedModelContainer.mainContext
        let conversationRecord = try NexusAppIntentSupport.fetchConversation(id: conversation.id)
        conversationRecord.toolAccessMode = toolAccess.conversationMode
        conversationRecord.updatedAt = .now
        try modelContext.save()
        return .result(dialog: IntentDialog("Updated tool access for \(conversationRecord.title)."))
    }
}

struct SetNexusConversationToolCallLimitIntent: AppIntent {
    static var title: LocalizedStringResource = "Set Tool Call Limit"
    static var description = IntentDescription("Set the tool call limit for a Nexus conversation.")
    static var parameterSummary: some ParameterSummary {
        Summary("Set the tool call limit for \(\.$conversation) to \(\.$toolCallLimit)")
    }

    @Parameter(title: "Conversation")
    var conversation: NexusConversationEntity

    @Parameter(title: "Tool Call Limit")
    var toolCallLimit: Int

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let modelContext = PersistenceController.sharedModelContainer.mainContext
        let conversationRecord = try NexusAppIntentSupport.fetchConversation(id: conversation.id)
        conversationRecord.toolCallLimit = StartNexusConversationIntent.resolvedToolCallLimit(toolCallLimit)
        conversationRecord.updatedAt = .now
        try modelContext.save()
        return .result(dialog: IntentDialog("Updated the tool call limit for \(conversationRecord.title)."))
    }
}

struct NexusShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartNexusConversationIntent(),
            phrases: [
                "Ask \(.applicationName)",
                "Start a conversation in \(.applicationName)",
                "Ask \(.applicationName) about \(\.$project)"
            ],
            shortTitle: "Start Chat",
            systemImageName: "bubble.left.and.bubble.right"
        )
        AppShortcut(
            intent: ContinueLatestNexusConversationIntent(),
            phrases: [
                "Continue my latest conversation in \(.applicationName)",
                "Reply to my recent chat in \(.applicationName)"
            ],
            shortTitle: "Continue Latest",
            systemImageName: "ellipsis.message"
        )
        AppShortcut(
            intent: ContinueNexusConversationIntent(),
            phrases: [
                "Continue a conversation in \(.applicationName)",
                "Reply in \(.applicationName)",
                "Continue \(\.$conversation) in \(.applicationName)"
            ],
            shortTitle: "Continue Chat",
            systemImageName: "text.bubble"
        )
        AppShortcut(
            intent: FindNexusConversationIntent(),
            phrases: [
                "Find a conversation in \(.applicationName)",
                "Open a matching chat in \(.applicationName)"
            ],
            shortTitle: "Find Chat",
            systemImageName: "magnifyingglass"
        )
        AppShortcut(
            intent: FindNexusProjectIntent(),
            phrases: [
                "Find a project in \(.applicationName)",
                "Open a matching project in \(.applicationName)"
            ],
            shortTitle: "Find Project",
            systemImageName: "folder.badge.questionmark"
        )
        AppShortcut(
            intent: OpenNexusProjectIntent(),
            phrases: [
                "Open a project in \(.applicationName)",
                "Show my \(.applicationName) project",
                "Open \(\.$target) in \(.applicationName)"
            ],
            shortTitle: "Open Project",
            systemImageName: "folder"
        )
        AppShortcut(
            intent: CreateNexusProjectIntent(),
            phrases: [
                "Create a project in \(.applicationName)",
                "Make a new \(.applicationName) project"
            ],
            shortTitle: "Create Project",
            systemImageName: "folder.badge.plus"
        )
        AppShortcut(
            intent: RenameNexusConversationIntent(),
            phrases: [
                "Rename a conversation in \(.applicationName)",
                "Rename \(\.$conversation) in \(.applicationName)"
            ],
            shortTitle: "Rename Chat",
            systemImageName: "pencil"
        )
        AppShortcut(
            intent: OpenNewNexusConversationIntent(),
            phrases: [
                "Open a new conversation in \(.applicationName)",
                "New chat in \(.applicationName)",
                "Start a blank chat in \(.applicationName)"
            ],
            shortTitle: "New Chat",
            systemImageName: "square.and.pencil"
        )
        AppShortcut(
            intent: SetPinnedNexusConversationIntent(),
            phrases: [
                "Pin a conversation in \(.applicationName)",
                "Pin \(\.$conversation) in \(.applicationName)"
            ],
            shortTitle: "Pin Chat",
            systemImageName: "pin"
        )
    }
}
