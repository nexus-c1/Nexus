import SwiftUI
import SwiftData
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct ProjectDetailView: View {
    @Environment(\.modelContext) private var modelContext

    let project: Project
    let conversations: [Conversation]
    let onOpenConversation: (UUID) -> Void

    @State private var snapshot: ProjectWorkspaceSnapshot?
    @State private var projectMemoryText = ""
    @State private var loadErrorMessage: String?
    @State private var isLoading = false
    @State private var isImportingFiles = false
    @State private var exportDocument: ProjectFileDocument?
    @State private var exportFilename = ""
    @State private var isExportingFile = false
    @State private var projectExportDocument: ProjectArchiveDocument?
    @State private var projectExportFilename = ""
    @State private var isExportingProject = false

    private let workspaceService = ProjectWorkspaceService()
    private let memoryService = MemoryContextService()

    var body: some View {
        List {
            Section {
                LabeledContent(
                    AppLocalization.string("Storage", default: "Storage"),
                    value: project.storageDomain.displayName
                )
                LabeledContent(
                    AppLocalization.string("Folder", default: "Folder"),
                    value: snapshot?.descriptor.folderName ?? project.workspaceFolderName
                )
                LabeledContent(
                    AppLocalization.string("Files", default: "Files"),
                    value: "\(snapshot?.fileEntries.count ?? 0)"
                )
                LabeledContent(
                    AppLocalization.string("Updated", default: "Updated"),
                    value: project.updatedAt.formatted(date: .abbreviated, time: .shortened)
                )
                HStack {
                    Button(AppLocalization.string("Import Files…", default: "Import Files…")) {
                        isImportingFiles = true
                    }
                    Button(AppLocalization.string("Export Project…", default: "Export Project…")) {
                        exportProjectArchive()
                    }
                    Spacer()
                    Button(AppLocalization.string("Reveal Workspace", default: "Reveal Workspace")) {
                        revealWorkspace()
                    }
                }
                Toggle(
                    AppLocalization.string("Allow System Memory", default: "Allow System Memory"),
                    isOn: allowSystemMemoryBinding
                )
            } header: {
                Text(AppLocalization.string("Project Details", default: "Project Details"))
            }

            Section {
                if isLoading {
                    ProgressView()
                } else if (snapshot?.summaryText ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(AppLocalization.string("No summary yet.", default: "No summary yet."))
                        .foregroundStyle(.secondary)
                } else {
                    RenderedMarkdownText(
                        sourceText: snapshot?.summaryText ?? "",
                        alignment: .leading
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } header: {
                Text(AppLocalization.string("Summary", default: "Summary"))
            }

            Section {
                if isLoading {
                    ProgressView()
                } else if projectMemoryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(AppLocalization.string("No project memory yet.", default: "No project memory yet."))
                        .foregroundStyle(.secondary)
                } else {
                    RenderedMarkdownText(
                        sourceText: projectMemoryText,
                        alignment: .leading
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } header: {
                Text(AppLocalization.string("Project Memory", default: "Project Memory"))
            } footer: {
                Text(
                    project.allowsSystemMemoryContext
                        ? AppLocalization.string("This project can inherit universal system memory in addition to its own project memory.", default: "This project can inherit universal system memory in addition to its own project memory.")
                        : AppLocalization.string("This project is isolated. The model can only see this project's own memory by default.", default: "This project is isolated. The model can only see this project's own memory by default.")
                )
            }

            Section {
                if isLoading {
                    ProgressView()
                } else if (snapshot?.fileEntries ?? []).isEmpty {
                    Text(AppLocalization.string("No files in this project yet.", default: "No files in this project yet."))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(snapshot?.fileEntries ?? []) { entry in
                        HStack(spacing: 10) {
                            Label(entry.relativePath, systemImage: entry.isDirectory ? "folder" : "doc")
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            if entry.isDirectory == false {
                                Button(AppLocalization.string("Export File", default: "Export File")) {
                                    exportProjectFile(entry)
                                }
                                .buttonStyle(.borderless)
                            }
                            Button(AppLocalization.string("Open", default: "Open")) {
                                openProjectEntry(entry)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            } header: {
                Text(AppLocalization.string("Files", default: "Files"))
            }

            Section {
                if conversations.isEmpty {
                    Text(AppLocalization.string("No conversations in this project yet.", default: "No conversations in this project yet."))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sortedConversations) { conversation in
                        Button {
                            onOpenConversation(conversation.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(conversation.title)
                                    .foregroundStyle(.primary)
                                Text(conversation.updatedAt, format: .dateTime.month().day().hour().minute())
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Text(AppLocalization.string("Sub-Conversations", default: "Sub-Conversations"))
            }

            if let loadErrorMessage {
                Section {
                    Text(loadErrorMessage)
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(project.title)
        .task(id: projectDetailSignature) {
            await loadProjectContents()
        }
        .refreshable {
            await loadProjectContents()
        }
        .fileImporter(
            isPresented: $isImportingFiles,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            handleProjectImport(result)
        }
        .fileExporter(
            isPresented: $isExportingFile,
            document: exportDocument ?? ProjectFileDocument(data: Data()),
            contentType: .data,
            defaultFilename: exportFilename
        ) { result in
            if case .failure(let error) = result {
                loadErrorMessage = error.localizedDescription
            }
            exportDocument = nil
        }
        .fileExporter(
            isPresented: $isExportingProject,
            document: projectExportDocument ?? ProjectArchiveDocument(data: Data()),
            contentType: .nexusCompressedProject,
            defaultFilename: projectExportFilename
        ) { result in
            if case .failure(let error) = result {
                loadErrorMessage = error.localizedDescription
            }
            projectExportDocument = nil
        }
    }

    private var sortedConversations: [Conversation] {
        conversations.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned {
                return lhs.pinned && !rhs.pinned
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    private var projectDetailSignature: String {
        "\(project.id.uuidString)-\(project.updatedAt.timeIntervalSinceReferenceDate)-\(conversations.count)-\(project.allowsSystemMemoryContext)"
    }

    private var allowSystemMemoryBinding: Binding<Bool> {
        Binding(
            get: { project.allowsSystemMemoryContext },
            set: { newValue in
                project.allowsSystemMemoryContext = newValue
                project.updatedAt = .now
                try? modelContext.save()
            }
        )
    }

    private func loadProjectContents() async {
        isLoading = true
        defer { isLoading = false }

        do {
            snapshot = try workspaceService.snapshot(for: project)
            projectMemoryText = try memoryService.readProjectMemoryMarkdown(for: project)
            loadErrorMessage = nil
        } catch {
            snapshot = nil
            projectMemoryText = ""
            loadErrorMessage = error.localizedDescription
        }
    }

    private func handleProjectImport(_ result: Result<[URL], Error>) {
        do {
            let urls = try result.get()
            guard urls.isEmpty == false else {
                loadErrorMessage = nil
                return
            }
            _ = try workspaceService.importFiles(urls, into: project)
            project.updatedAt = .now
            try? modelContext.save()
            loadErrorMessage = nil
            Task {
                await loadProjectContents()
            }
        } catch {
            loadErrorMessage = error.localizedDescription
        }
    }

    private func exportProjectFile(_ entry: ProjectWorkspaceFileEntry) {
        guard let url = workspaceService.fileURL(for: project, relativePath: entry.relativePath) else {
            return
        }
        guard let data = try? Data(contentsOf: url) else {
            return
        }
        exportDocument = ProjectFileDocument(data: data)
        exportFilename = url.lastPathComponent
        isExportingFile = true
    }

    private func exportProjectArchive() {
        Task {
            do {
                let export = try await ProjectArchiveService(modelContext: modelContext).makeExportDocument(projectID: project.id)
                projectExportDocument = export.document
                projectExportFilename = export.filename
                isExportingProject = true
                loadErrorMessage = nil
            } catch {
                loadErrorMessage = error.localizedDescription
            }
        }
    }

    private func openProjectEntry(_ entry: ProjectWorkspaceFileEntry) {
        guard let url = workspaceService.fileURL(for: project, relativePath: entry.relativePath) else {
            return
        }
        openURL(url)
    }

    private func revealWorkspace() {
        openURL(workspaceService.descriptor(for: project).projectDirectoryURL)
    }

    private func openURL(_ url: URL) {
#if os(macOS)
        NSWorkspace.shared.open(url)
#elseif os(iOS)
        UIApplication.shared.open(url)
#endif
    }
}

private struct ProjectFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration _: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
