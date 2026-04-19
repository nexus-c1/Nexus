import SwiftData
import SwiftUI
import Textual

private enum WatchRoute: Hashable {
    case conversation(UUID)
    case projects
    case project(UUID)
    case settings
    case providerSettings
    case behaviorSettings
    case contextSettings
    case namingSettings
    case toolSettings
}

enum WatchAppInfo {
    static var versionDisplay: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Project.updatedAt, order: .reverse) private var projects: [Project]
    @Query(sort: \Conversation.updatedAt, order: .reverse) private var conversations: [Conversation]
    @Query(sort: \Branch.updatedAt, order: .reverse) private var branches: [Branch]
    @Query(sort: \Turn.createdAt, order: .reverse) private var turns: [Turn]
    @Query(sort: \ModelServiceSettings.updatedAt, order: .reverse) private var settingsRecords: [ModelServiceSettings]

    @State private var path: [WatchRoute] = []
    @State private var draftConversationRoute: WatchRoute?
    @State private var createConversationErrorMessage: String?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Button {
                        createConversationAndOpen(projectID: nil)
                    } label: {
                        Label("New Chat", systemImage: "square.and.pencil")
                    }

                    NavigationLink(value: WatchRoute.projects) {
                        Label("Projects", systemImage: "folder")
                    }

                    NavigationLink(value: WatchRoute.settings) {
                        Label("Settings", systemImage: "gearshape")
                    }
                }

                Section("Recent Chats") {
                    if conversationSummaries.isEmpty {
                        Text("No conversations yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(conversationSummaries) { summary in
                            NavigationLink(value: WatchRoute.conversation(summary.id)) {
                                ConversationRow(summary: summary)
                            }
                        }
                    }
                }

                if projectSummaries.isEmpty == false {
                    Section("Projects") {
                        ForEach(projectSummaries.prefix(3)) { summary in
                            NavigationLink(value: WatchRoute.project(summary.id)) {
                                ProjectRow(summary: summary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Nexus")
            .navigationDestination(for: WatchRoute.self, destination: destinationView)
            .alert("Unable to Create Chat", isPresented: createConversationErrorAlertIsPresented) {
                Button("OK", role: .cancel) {
                    createConversationErrorMessage = nil
                }
            } message: {
                Text(createConversationErrorMessage ?? "Please try again.")
            }
            .task(id: draftConversationRoute) {
                guard let draftConversationRoute else {
                    return
                }
                path.append(draftConversationRoute)
                self.draftConversationRoute = nil
            }
        }
    }

    @ViewBuilder
    private func destinationView(for route: WatchRoute) -> some View {
        switch route {
        case .conversation(let conversationID):
            WatchConversationDetailView(conversationID: conversationID)
        case .projects:
            WatchProjectsView(openConversation: openConversation, openProject: openProject)
        case .project(let projectID):
            WatchProjectDetailView(
                projectID: projectID,
                openConversation: openConversation,
                createConversationInProject: createConversationAndOpen(projectID:)
            )
        case .settings:
            WatchSettingsView()
        case .providerSettings:
            if let watchSettings {
                WatchProviderSettingsView(settings: watchSettings)
            }
        case .behaviorSettings:
            if let watchSettings {
                WatchBehaviorSettingsView(settings: watchSettings)
            }
        case .contextSettings:
            if let watchSettings {
                WatchContextSettingsView(settings: watchSettings)
            }
        case .namingSettings:
            if let watchSettings {
                WatchNamingSettingsView(settings: watchSettings)
            }
        case .toolSettings:
            if let watchSettings {
                WatchToolSettingsView(settings: watchSettings)
            }
        }
    }

    private var conversationSummaries: [WatchConversationSummary] {
        conversations
            .filter { $0.archived == false }
            .sorted {
                if $0.pinned != $1.pinned {
                    return $0.pinned && !$1.pinned
                }
                return $0.updatedAt > $1.updatedAt
            }
            .map { conversation in
                let primaryBranch = branches.first(where: { $0.conversationID == conversation.id && $0.isPrimary })
                    ?? branches.first(where: { $0.id == conversation.primaryBranchID })
                    ?? branches.first(where: { $0.conversationID == conversation.id })
                let headTurn = turns.first(where: { $0.id == primaryBranch?.headTurnID })
                let preview = headTurn?.contentPreview.trimmingCharacters(in: .whitespacesAndNewlines)
                let projectTitle = projects.first(where: { $0.id == conversation.projectID })?.title
                return WatchConversationSummary(
                    id: conversation.id,
                    title: conversation.title,
                    preview: preview?.isEmpty == false ? preview! : "Open conversation",
                    updatedAt: conversation.updatedAt,
                    projectTitle: projectTitle
                )
            }
    }

    private var projectSummaries: [WatchProjectSummary] {
        projects
            .filter { $0.archived == false }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map { project in
                WatchProjectSummary(
                    id: project.id,
                    title: project.title,
                    storageLabel: project.storageDomain.displayName,
                    conversationCount: conversations.filter { $0.projectID == project.id && $0.archived == false }.count,
                    updatedAt: project.updatedAt
                )
            }
    }

    private func createConversationAndOpen(projectID: UUID?) {
        let store = WatchConversationStore(modelContext: modelContext, deviceID: WatchAppDevice.currentID)
        do {
            let conversation = try store.createConversation(projectID: projectID)
            draftConversationRoute = .conversation(conversation.id)
        } catch {
            createConversationErrorMessage = error.localizedDescription
        }
    }

    private func openConversation(_ id: UUID) {
        path.append(.conversation(id))
    }

    private func openProject(_ id: UUID) {
        path.append(.project(id))
    }

    private var watchSettings: ModelServiceSettings? {
        settingsRecords.first(where: { $0.singletonID == ModelServiceSettings.defaultSingletonID }) ?? settingsRecords.first
    }

    private var createConversationErrorAlertIsPresented: Binding<Bool> {
        Binding(
            get: { createConversationErrorMessage != nil },
            set: { newValue in
                if newValue == false {
                    createConversationErrorMessage = nil
                }
            }
        )
    }
}

