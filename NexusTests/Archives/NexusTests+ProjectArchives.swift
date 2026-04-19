import Foundation
import SwiftData
import Testing
@testable import Nexus

@MainActor
extension NexusTests {
    @Test func chatArchiveImportPreservesPinnedAndArchivedFlags() throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let store = SwiftDataConversationStore(modelContext: context, deviceID: "test-device")
        let conversation = try store.createConversation(title: "Flagged Chat")
        conversation.pinned = true
        conversation.archived = true
        try context.save()

        let archiveService = ChatArchiveService(modelContext: context)
        let export = try archiveService.makeExportDocument(conversationID: conversation.id)
        let archiveURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("ncc")
        try export.document.data.write(to: archiveURL)
        defer { try? FileManager.default.removeItem(at: archiveURL) }

        let imported = try archiveService.importChat(from: archiveURL)

        #expect(imported.pinned == true)
        #expect(imported.archived == true)
    }

    @Test func projectArchiveRoundTripPreservesConversationsAndSkipsTransientFiles() async throws {
        let sourceContainer = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let sourceContext = ModelContext(sourceContainer)
        let store = SwiftDataConversationStore(modelContext: sourceContext, deviceID: "test-device")
        let project = try store.createProject(title: "Archive Project")
        let conversation = try store.createConversation(title: "Inside Project", projectID: project.id)
        _ = try store.appendTurn(conversationID: conversation.id, branchID: try #require(conversation.primaryBranchID), role: .user, text: "hello")

        let descriptor = ProjectWorkspaceService().descriptor(for: project)
        try "durable".write(to: descriptor.sourcesDirectoryURL.appending(path: "main.txt"), atomically: true, encoding: .utf8)
        try "transient".write(to: descriptor.logsDirectoryURL.appending(path: "debug.log"), atomically: true, encoding: .utf8)

        let exportService = ProjectArchiveService(modelContext: sourceContext)
        let export = try await exportService.makeExportDocument(projectID: project.id)
        let archiveURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("ncp")
        try export.document.data.write(to: archiveURL)
        defer { try? FileManager.default.removeItem(at: archiveURL) }

        let entries = try SimpleZipArchive.readArchive(data: export.document.data)
        #expect(entries.contains(where: { $0.path == "project.json" }))
        #expect(entries.contains(where: { $0.path == "workspace/Sources/main.txt" }))
        #expect(entries.contains(where: { $0.path == "workspace/Logs/debug.log" }) == false)

        let targetContainer = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let targetContext = ModelContext(targetContainer)
        let importedProject = try await ProjectArchiveService(modelContext: targetContext).importProject(from: archiveURL)

        let importedConversations = try targetContext.fetch(FetchDescriptor<Conversation>())
            .filter { $0.projectID == importedProject.id }
        #expect(importedConversations.count == 1)
        #expect(importedConversations.first?.title == "Inside Project")

        let importedDescriptor = ProjectWorkspaceService().descriptor(for: importedProject)
        #expect(FileManager.default.fileExists(atPath: importedDescriptor.sourcesDirectoryURL.appending(path: "main.txt").path))
        #expect(FileManager.default.fileExists(atPath: importedDescriptor.logsDirectoryURL.appending(path: "debug.log").path) == false)
    }

    @Test func projectArchiveImportRejectsReservedProjectPaths() async throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let payload = ProjectArchivePayload(
            formatVersion: 1,
            exportedAt: .now,
            project: .init(
                title: "Reserved Path Project",
                createdAt: .now,
                updatedAt: .now,
                allowsSystemMemoryContext: true,
                summaryText: "summary",
                memoryText: "memory"
            ),
            files: [
                .init(relativePath: "summary.md", sizeBytes: 7)
            ],
            conversations: []
        )

        let archiveURL = try writeArchiveToTemporaryFile(
            entries: [
                .init(path: "project.json", data: try ProjectArchiveCoders.encoder.encode(payload)),
                .init(path: "workspace/summary.md", data: Data("evil".utf8))
            ],
            fileExtension: "ncp"
        )
        defer { try? FileManager.default.removeItem(at: archiveURL) }

        await #expect(throws: ProjectArchiveError.self) {
            try await ProjectArchiveService(modelContext: context).importProject(from: archiveURL)
        }
    }

    @Test func projectArchiveImportRejectsDuplicateArchiveEntries() async throws {
        let container = PersistenceController.makeModelContainer(isStoredInMemoryOnly: true)
        let context = ModelContext(container)
        let payload = ProjectArchivePayload(
            formatVersion: 1,
            exportedAt: .now,
            project: .init(
                title: "Duplicate Entry Project",
                createdAt: .now,
                updatedAt: .now,
                allowsSystemMemoryContext: true,
                summaryText: "summary",
                memoryText: "memory"
            ),
            files: [],
            conversations: []
        )
        let archiveURL = try writeArchiveToTemporaryFile(
            entries: [
                .init(path: "project.json", data: try ProjectArchiveCoders.encoder.encode(payload)),
                .init(path: "project.json", data: try ProjectArchiveCoders.encoder.encode(payload))
            ],
            fileExtension: "ncp"
        )
        defer { try? FileManager.default.removeItem(at: archiveURL) }

        await #expect(throws: ProjectArchiveError.self) {
            try await ProjectArchiveService(modelContext: context).importProject(from: archiveURL)
        }
    }

    @Test func simpleZipArchiveRejectsOversizedInflatedPayloads() throws {
        let archive = try SimpleZipArchive.makeArchive(entries: [
            .init(path: "conversation.json", data: Data(repeating: 0x41, count: 32))
        ])

        #expect(throws: ChatTransferError.self) {
            try SimpleZipArchive.readArchive(data: archive, maximumUncompressedBytes: 16)
        }
    }
}
