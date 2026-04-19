import Foundation
import Combine
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let nexusCompressedChat = UTType(exportedAs: "com.nexus.chat-package", conformingTo: .zip)
    static let nexusCompressedProject = UTType(exportedAs: "com.nexus.project-package", conformingTo: .zip)
}

final class ChatTransferController: ObservableObject {
    @Published var currentConversationID: UUID?
    @Published var currentConversationTitle: String?
    @Published var exportRequestToken = 0
    @Published var importRequestToken = 0

    func updateSelection(conversationID: UUID?, title: String?) {
        currentConversationID = conversationID
        currentConversationTitle = title
    }

    func requestExportCurrentConversation() {
        exportRequestToken += 1
    }

    func requestImportChat() {
        importRequestToken += 1
    }
}

struct ChatTransferCommands: Commands {
    @ObservedObject var controller: ChatTransferController

    var body: some Commands {
        CommandMenu(AppLocalization.string("Chat", default: "Chat")) {
            Button(AppLocalization.string("Import Chat…", default: "Import Chat…")) {
                controller.requestImportChat()
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])

            Button(AppLocalization.string("Export Current Chat…", default: "Export Current Chat…")) {
                controller.requestExportCurrentConversation()
            }
            .keyboardShortcut("e", modifiers: [.command, .shift])
            .disabled(controller.currentConversationID == nil)
        }
    }
}

struct ChatArchiveDocument: FileDocument {
    static var readableContentTypes: [UTType] = [.nexusCompressedChat]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw ChatTransferError.invalidArchive
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct SyncedChatDocument: Sendable {
    let conversationID: UUID
    let updatedAt: Date
    let folderName: String
    let payloadData: Data
}

struct SyncedChatDocumentSummary: Sendable {
    let conversationID: UUID
    let updatedAt: Date
    let folderName: String
}

struct ChatArchiveImportPreview: Sendable {
    let conversationID: UUID
    let title: String
    let exportedAt: Date
    let updatedAt: Date
    let branchCount: Int
    let turnCount: Int
}

struct ProjectArchiveImportPreview: Sendable {
    let title: String
    let exportedAt: Date
    let updatedAt: Date
    let fileCount: Int
    let totalBytes: Int64
    let allowsSystemMemoryContext: Bool
}

struct ProjectArchiveDocument: FileDocument {
    static var readableContentTypes: [UTType] = [.nexusCompressedProject]

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw ProjectArchiveError.invalidArchive
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum ChatTransferError: LocalizedError {
    case conversationNotFound(UUID)
    case invalidArchive
    case invalidArchiveEntry(String)
    case invalidArchiveReference(String)
    case missingConversationPayload
    case unsupportedArchiveVersion(Int)
    case unsupportedCompressionMethod(UInt16)
    case archiveTooLarge(Int64)

    var errorDescription: String? {
        switch self {
        case .conversationNotFound(let id):
            return "Conversation not found for export: \(id.uuidString)"
        case .invalidArchive:
            return "The selected archive isn't a valid Nexus chat package."
        case .invalidArchiveEntry(let path):
            return "The archive entry is malformed: \(path)."
        case .invalidArchiveReference(let field):
            return "The archive contains an invalid reference for \(field)."
        case .missingConversationPayload:
            return "The archive doesn't contain a conversation payload."
        case .unsupportedArchiveVersion(let version):
            return "Unsupported Nexus archive format version: \(version)."
        case .unsupportedCompressionMethod(let method):
            return "Unsupported archive compression method: \(method)."
        case .archiveTooLarge(let size):
            return "The chat archive is too large to import safely (\(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)))."
        }
    }
}

