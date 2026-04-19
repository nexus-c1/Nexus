import SwiftData
import SwiftUI

struct WatchProjectsView: View {
    @Query(sort: \Project.updatedAt, order: .reverse) private var projects: [Project]
    let openConversation: (UUID) -> Void
    let openProject: (UUID) -> Void

    var body: some View {
        List {
            if activeProjects.isEmpty {
                Text("No synced projects yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(activeProjects) { project in
                    Button {
                        openProject(project.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(project.title)
                                .font(.headline)
                                .lineLimit(1)
                            Text(project.storageDomain.displayName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Projects")
    }

    private var activeProjects: [Project] {
        projects.filter { $0.archived == false }
    }
}

struct WatchProjectDetailView: View {
    @Query(sort: \Project.updatedAt, order: .reverse) private var projects: [Project]
    @Query(sort: \Conversation.updatedAt, order: .reverse) private var conversations: [Conversation]

    let projectID: UUID
    let openConversation: (UUID) -> Void
    let createConversationInProject: (UUID?) -> Void

    var body: some View {
        List {
            if let project {
                Section {
                    LabeledRow(label: "Storage", value: project.storageDomain.displayName)
                    LabeledRow(label: "Folder", value: project.workspaceFolderName)
                    LabeledRow(label: "Updated", value: project.updatedAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledRow(label: "System Memory", value: project.allowsSystemMemoryContext ? "Allowed" : "Isolated")

                    Button("New Chat in Project") {
                        createConversationInProject(project.id)
                    }
                }

                Section("Conversations") {
                    if projectConversations.isEmpty {
                        Text("No conversations in this project yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(projectConversations) { conversation in
                            Button {
                                openConversation(conversation.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(conversation.title)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(conversation.updatedAt, style: .relative)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                Text("Project not found.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle(project?.title ?? "Project")
    }

    private var project: Project? {
        projects.first(where: { $0.id == projectID })
    }

    private var projectConversations: [Conversation] {
        conversations
            .filter { $0.projectID == projectID && $0.archived == false }
            .sorted { $0.updatedAt > $1.updatedAt }
    }
}

