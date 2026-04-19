import Foundation
import SwiftData

private struct ICloudChatSyncState {
    struct Entry {
        let conversationID: UUID
        let updatedAt: Date
    }

    var knownDocuments: [Entry]
}

private struct ICloudRemoteChatTombstone {
    let conversationID: UUID
    let deletedAt: Date
    let url: URL
}

private struct ICloudChatTombstoneRecord {
    let conversationID: UUID
    let deletedAt: Date
}

enum ICloudDriveSyncTransport {
    private struct RemoteChatDocument {
        enum Kind {
            case payloadDirectory
            case archive
        }

        let conversationID: UUID
        let updatedAt: Date
        let data: Data
        let kind: Kind
        let sourceURL: URL
    }

    nonisolated static func perform(
        modelContainer: ModelContainer,
        localConfiguration: DriveConfiguration,
        progress: (@Sendable (DriveSyncProgress) async -> Void)? = nil
    ) async throws -> DriveSyncResult {
        try await Task.detached(priority: .utility) {
            await Self.reportProgress(.preparing, completed: 1, total: 1, progress: progress)
            let directories = try Self.resolveDirectories()
            await Self.reportProgress(.resolvingContainer, completed: 1, total: 1, progress: progress)
            let visibleMirrorDirectories = try Self.resolveVisibleMirrorDirectories()
            try await Self.syncChats(
                modelContainer: modelContainer,
                directories: directories,
                visibleMirrorDirectories: visibleMirrorDirectories,
                progress: progress
            )
            await Self.reportProgress(.syncingConfiguration, completed: 0, total: 1, progress: progress)
            let remoteConfiguration = try await Self.syncConfiguration(
                directories: directories,
                visibleMirrorDirectories: visibleMirrorDirectories,
                localConfiguration: localConfiguration
            )
            await Self.reportProgress(.syncingConfiguration, completed: 1, total: 1, progress: progress)
            return DriveSyncResult(
                rootDirectoryURL: directories.root,
                remoteConfiguration: remoteConfiguration
            )
        }.value
    }

    nonisolated static func resolveDirectories() throws -> SyncDirectories {
        let fileManager = FileManager.default
        let tokenAvailable = fileManager.ubiquityIdentityToken != nil
        let candidates = containerIdentifierCandidates()
        let configuredCandidates = candidates.compactMap { $0 }

        guard configuredCandidates.isEmpty == false else {
            throw ICloudDriveSyncError.notConfigured(bundleIdentifier: Bundle.main.bundleIdentifier)
        }

        var containerURL: URL?
        for candidate in candidates {
            containerURL = fileManager.url(forUbiquityContainerIdentifier: candidate)
            if containerURL != nil {
                break
            }
        }

        guard let containerURL else {
            if tokenAvailable == false {
                throw ICloudDriveSyncError.unavailable
            }
            throw ICloudDriveSyncError.containerResolutionFailed(
                bundleIdentifier: Bundle.main.bundleIdentifier,
                candidates: configuredCandidates,
                tokenAvailable: tokenAvailable
            )
        }

        let documentsURL = containerURL.appending(path: "Documents", directoryHint: .isDirectory)
        let rootURL = documentsURL
        let chatsURL = rootURL.appending(path: "Chats", directoryHint: .isDirectory)
        let configURL = rootURL.appending(path: "Config", directoryHint: .isDirectory)

        try fileManager.createDirectory(at: chatsURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: configURL, withIntermediateDirectories: true)

        return SyncDirectories(root: rootURL, chats: chatsURL, config: configURL)
    }

    nonisolated static func syncChats(modelContainer: ModelContainer, directories: SyncDirectories) async throws {
        try await syncChats(
            modelContainer: modelContainer,
            directories: directories,
            visibleMirrorDirectories: nil,
            progress: nil
        )
    }

    nonisolated static func syncChats(
        modelContainer: ModelContainer,
        directories: SyncDirectories,
        visibleMirrorDirectories: VisibleMirrorDirectories?,
        progress: (@Sendable (DriveSyncProgress) async -> Void)?
    ) async throws {
        let localSummaries = try await MainActor.run {
            let context = ModelContext(modelContainer)
            let archiveService = ChatArchiveService(modelContext: context)
            return try archiveService.syncedDocumentSummaries()
        }
        let localSummariesByID = Dictionary(localSummaries.map { ($0.conversationID, $0) }, uniquingKeysWith: { current, _ in current })
        let fileManager = FileManager.default
        let tombstonesDirectory = directories.config.appending(path: "ChatTombstones", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: tombstonesDirectory, withIntermediateDirectories: true)
        let stateURL = syncStateURL(directories: directories, visibleMirrorDirectories: visibleMirrorDirectories)
        let previousState = loadChatSyncState(from: stateURL)
        var remoteTombstones = try loadRemoteChatTombstones(from: tombstonesDirectory, fileManager: fileManager)
        let locallyDeletedEntries = previousState.knownDocuments.filter {
            localSummariesByID[$0.conversationID] == nil
        }
        let deletionUnitCount = locallyDeletedEntries.count + remoteTombstones.count
        await reportProgress(.applyingDeletions, completed: 0, total: deletionUnitCount, progress: progress)
        for (index, previousEntry) in locallyDeletedEntries.enumerated() {
            let deletedAt = Date()
            let tombstoneURL = tombstonesDirectory.appending(path: "\(previousEntry.conversationID.uuidString).json")
            let existingDeletedAt = remoteTombstones[previousEntry.conversationID]?.deletedAt ?? .distantPast
            if deletedAt > existingDeletedAt {
                let record = ICloudChatTombstoneRecord(conversationID: previousEntry.conversationID, deletedAt: deletedAt)
                try writeChatTombstone(record, to: tombstoneURL)
                remoteTombstones[previousEntry.conversationID] = ICloudRemoteChatTombstone(
                    conversationID: record.conversationID,
                    deletedAt: record.deletedAt,
                    url: tombstoneURL
                )
            }
            removeChatArtifacts(conversationID: previousEntry.conversationID, in: directories.chats, fileManager: fileManager)
            if let visibleMirrorDirectories {
                removeChatArtifacts(conversationID: previousEntry.conversationID, in: visibleMirrorDirectories.chats, fileManager: fileManager)
            }
            await reportProgress(.applyingDeletions, completed: index + 1, total: deletionUnitCount, progress: progress)
        }

        for (index, tombstone) in remoteTombstones.values.enumerated() {
            let currentLocalSummary = try await currentLocalSummary(conversationID: tombstone.conversationID, modelContainer: modelContainer)
            guard let currentLocalSummary, tombstone.deletedAt >= currentLocalSummary.updatedAt else {
                await reportProgress(.applyingDeletions, completed: locallyDeletedEntries.count + index + 1, total: deletionUnitCount, progress: progress)
                continue
            }
            try await MainActor.run {
                let context = ModelContext(modelContainer)
                try ConversationDeletionService(modelContext: context).deleteConversation(conversationID: tombstone.conversationID)
            }
            if let visibleMirrorDirectories {
                removeChatArtifacts(conversationID: tombstone.conversationID, in: visibleMirrorDirectories.chats, fileManager: fileManager)
            }
            await reportProgress(.applyingDeletions, completed: locallyDeletedEntries.count + index + 1, total: deletionUnitCount, progress: progress)
        }

        let remoteURLs = try fileManager.contentsOfDirectory(
            at: directories.chats,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        var remoteDocumentsByConversationID: [UUID: RemoteChatDocument] = [:]

        await reportProgress(.scanningChats, completed: 0, total: remoteURLs.count, progress: progress)
        for (index, url) in remoteURLs.enumerated() {
            guard let remoteDocument = try await loadRemoteChatDocument(from: url, fileManager: fileManager) else {
                await reportProgress(.scanningChats, completed: index + 1, total: remoteURLs.count, progress: progress)
                continue
            }
            if let current = remoteDocumentsByConversationID[remoteDocument.conversationID],
               current.updatedAt >= remoteDocument.updatedAt {
                await reportProgress(.scanningChats, completed: index + 1, total: remoteURLs.count, progress: progress)
                continue
            }
            remoteDocumentsByConversationID[remoteDocument.conversationID] = remoteDocument
            await reportProgress(.scanningChats, completed: index + 1, total: remoteURLs.count, progress: progress)
        }

        await reportProgress(.applyingRemoteChats, completed: 0, total: remoteDocumentsByConversationID.count, progress: progress)
        for (index, remoteDocument) in remoteDocumentsByConversationID.values.enumerated() {
            if let tombstone = remoteTombstones[remoteDocument.conversationID], tombstone.deletedAt >= remoteDocument.updatedAt {
                if fileManager.fileExists(atPath: remoteDocument.sourceURL.path) {
                    try? fileManager.removeItem(at: remoteDocument.sourceURL)
                }
                if let visibleMirrorDirectories {
                    removeChatArtifacts(conversationID: remoteDocument.conversationID, in: visibleMirrorDirectories.chats, fileManager: fileManager)
                }
                await reportProgress(.applyingRemoteChats, completed: index + 1, total: remoteDocumentsByConversationID.count, progress: progress)
                continue
            }

            let currentLocalSummary = try await currentLocalSummary(conversationID: remoteDocument.conversationID, modelContainer: modelContainer)
            let localUpdatedAt = currentLocalSummary?.updatedAt ?? .distantPast
            guard remoteDocument.updatedAt > localUpdatedAt else {
                await reportProgress(.applyingRemoteChats, completed: index + 1, total: remoteDocumentsByConversationID.count, progress: progress)
                continue
            }

            try await MainActor.run {
                let context = ModelContext(modelContainer)
                let archiveService = ChatArchiveService(modelContext: context)
                switch remoteDocument.kind {
                case .payloadDirectory:
                    _ = try archiveService.upsertSyncedChatPayloadData(remoteDocument.data)
                case .archive:
                    _ = try archiveService.upsertSyncedChatArchiveData(remoteDocument.data)
                }
            }
            if let visibleMirrorDirectories {
                let visibleFolderURL = visibleMirrorDirectories.chats.appending(path: remoteDocument.conversationID.uuidString, directoryHint: .isDirectory)
                let visiblePayloadURL = visibleFolderURL.appending(path: "conversation.json")
                try fileManager.createDirectory(at: visibleFolderURL, withIntermediateDirectories: true)
                let payloadData = try payloadData(from: remoteDocument)
                try writeDataIfNeeded(payloadData, to: visiblePayloadURL)
            }
            await reportProgress(.applyingRemoteChats, completed: index + 1, total: remoteDocumentsByConversationID.count, progress: progress)
        }

        await reportProgress(.publishingLocalChats, completed: 0, total: localSummaries.count, progress: progress)
        for (index, summary) in localSummaries.enumerated() {
            let currentSummary = try await currentLocalSummary(conversationID: summary.conversationID, modelContainer: modelContainer)
            guard let currentSummary else {
                await reportProgress(.publishingLocalChats, completed: index + 1, total: localSummaries.count, progress: progress)
                continue
            }
            let remoteUpdatedAt = remoteDocumentsByConversationID[currentSummary.conversationID]?.updatedAt ?? .distantPast
            let remoteDeletedAt = remoteTombstones[currentSummary.conversationID]?.deletedAt ?? .distantPast
            guard currentSummary.updatedAt > max(remoteUpdatedAt, remoteDeletedAt) else {
                await reportProgress(.publishingLocalChats, completed: index + 1, total: localSummaries.count, progress: progress)
                continue
            }

            let document = try await MainActor.run {
                let context = ModelContext(modelContainer)
                let archiveService = ChatArchiveService(modelContext: context)
                return try archiveService.syncedDocument(conversationID: currentSummary.conversationID)
            }

            let folderURL = directories.chats.appending(path: document.folderName, directoryHint: .isDirectory)
            let payloadURL = folderURL.appending(path: "conversation.json")
            try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)
            try writeDataIfNeeded(document.payloadData, to: payloadURL)
            let tombstoneURL = tombstonesDirectory.appending(path: "\(document.conversationID.uuidString).json")
            if fileManager.fileExists(atPath: tombstoneURL.path) {
                let existingTombstoneDeletedAt = remoteTombstones[document.conversationID]?.deletedAt ?? .distantPast
                if currentSummary.updatedAt > existingTombstoneDeletedAt {
                    try? fileManager.removeItem(at: tombstoneURL)
                }
            }

            if let visibleMirrorDirectories {
                let visibleFolderURL = visibleMirrorDirectories.chats.appending(path: document.folderName, directoryHint: .isDirectory)
                let visiblePayloadURL = visibleFolderURL.appending(path: "conversation.json")
                try fileManager.createDirectory(at: visibleFolderURL, withIntermediateDirectories: true)
                try writeDataIfNeeded(document.payloadData, to: visiblePayloadURL)
            }
            await reportProgress(.publishingLocalChats, completed: index + 1, total: localSummaries.count, progress: progress)
        }

        let currentState = ICloudChatSyncState(
            knownDocuments: try await MainActor.run {
                let context = ModelContext(modelContainer)
                let archiveService = ChatArchiveService(modelContext: context)
                return try archiveService.syncedDocumentSummaries().map {
                    ICloudChatSyncState.Entry(conversationID: $0.conversationID, updatedAt: $0.updatedAt)
                }
            }
        )
        try writeChatSyncState(currentState, to: stateURL)
    }

    nonisolated static func syncConfiguration(
        directories: SyncDirectories,
        visibleMirrorDirectories: VisibleMirrorDirectories?,
        localConfiguration: DriveConfiguration
    ) async throws -> DriveConfiguration? {
        let configURL = directories.config.appending(path: "settings.json")
        let decoder = Foundation.JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let encoder = Foundation.JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let existingData = try? Data(contentsOf: configURL)
        if let existingData,
           let remoteConfiguration = try? await MainActor.run(body: {
               try decoder.decode(DriveConfiguration.self, from: existingData)
           }) {
            if remoteConfiguration.generatedAt > localConfiguration.generatedAt {
                return remoteConfiguration
            }
            let matchesLocalConfiguration = await MainActor.run {
                remoteConfiguration == localConfiguration
            }
            if matchesLocalConfiguration {
                if let visibleMirrorDirectories {
                    let visibleConfigURL = visibleMirrorDirectories.config.appending(path: "settings.json")
                    let visibleData = try await MainActor.run(body: {
                        try encoder.encode(remoteConfiguration.redactedForVisibleMirror())
                    })
                    try writeDataIfNeeded(visibleData, to: visibleConfigURL)
                }
                return nil
            }
        }

        let data = try await MainActor.run(body: {
            try encoder.encode(localConfiguration)
        })
        try writeDataIfNeeded(data, to: configURL)
        if let visibleMirrorDirectories {
            let visibleConfigURL = visibleMirrorDirectories.config.appending(path: "settings.json")
            let visibleData = try await MainActor.run(body: {
                try encoder.encode(localConfiguration.redactedForVisibleMirror())
            })
            try writeDataIfNeeded(visibleData, to: visibleConfigURL)
        }
        return nil
    }

    nonisolated static func resolveVisibleMirrorDirectories() throws -> VisibleMirrorDirectories? {
        let fileManager = FileManager.default
        guard let documentsURL = try? fileManager.url(
            for: .documentDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else {
            return nil
        }

        let rootURL = documentsURL
        let chatsURL = rootURL.appending(path: "Chats", directoryHint: .isDirectory)
        let configURL = rootURL.appending(path: "Config", directoryHint: .isDirectory)

        try fileManager.createDirectory(at: chatsURL, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: configURL, withIntermediateDirectories: true)

        return VisibleMirrorDirectories(root: rootURL, chats: chatsURL, config: configURL)
    }

    nonisolated static func containerIdentifierCandidates() -> [String?] {
        let bundleIdentifier = Bundle.main.bundleIdentifier
        let declaredContainers = (Bundle.main.object(forInfoDictionaryKey: "NSUbiquitousContainers") as? [String: Any])?
            .keys
            .sorted()

        var candidates: [String?] = []
        if let declaredContainers {
            for container in declaredContainers where candidates.contains(container) == false {
                candidates.append(container)
            }
        }
        if let bundleIdentifier {
            let defaultIdentifier = "iCloud.\(bundleIdentifier)"
            if candidates.contains(defaultIdentifier) == false {
                candidates.append(defaultIdentifier)
            }
        }
        candidates.append(nil)
        return candidates
    }

    nonisolated private static func reportProgress(
        _ phase: DriveSyncProgress.Phase,
        completed: Int,
        total: Int,
        progress: (@Sendable (DriveSyncProgress) async -> Void)?
    ) async {
        guard let progress else {
            return
        }
        let effectiveTotal = max(total, 1)
        let effectiveCompleted = total == 0 ? 1 : min(max(completed, 0), effectiveTotal)
        await progress(
            DriveSyncProgress(
                phase: phase,
                completedUnitCount: effectiveCompleted,
                totalUnitCount: effectiveTotal
            )
        )
    }

    nonisolated private static func isDirectory(_ url: URL, fileManager: FileManager) throws -> Bool {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey])
        if let isDirectory = values.isDirectory {
            return isDirectory
        }
        var isDirectory = ObjCBool(false)
        let exists = fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return exists && isDirectory.boolValue
    }

    nonisolated private static func loadRemoteChatDocument(
        from url: URL,
        fileManager: FileManager
    ) async throws -> RemoteChatDocument? {
        if try isDirectory(url, fileManager: fileManager) {
            let payloadURL = url.appending(path: "conversation.json")
            guard fileManager.fileExists(atPath: payloadURL.path) else {
                return nil
            }
            let data = try Data(contentsOf: payloadURL)
            let payload = try await decodeChatArchivePayload(from: data)
            return RemoteChatDocument(
                conversationID: payload.conversation.id,
                updatedAt: payload.conversation.updatedAt,
                data: data,
                kind: .payloadDirectory,
                sourceURL: url
            )
        }

        guard url.pathExtension.lowercased() == "ncc" else {
            return nil
        }

        let data = try Data(contentsOf: url)
        let entries = try SimpleZipArchive.readArchive(data: data)
        guard let payloadData = entries.first(where: { $0.path == "conversation.json" })?.data else {
            return nil
        }
        let payload = try await decodeChatArchivePayload(from: payloadData)
        return RemoteChatDocument(
            conversationID: payload.conversation.id,
            updatedAt: payload.conversation.updatedAt,
            data: data,
            kind: .archive,
            sourceURL: url
        )
    }

    nonisolated private static func payloadData(from remoteDocument: RemoteChatDocument) throws -> Data {
        switch remoteDocument.kind {
        case .payloadDirectory:
            return remoteDocument.data
        case .archive:
            let entries = try SimpleZipArchive.readArchive(data: remoteDocument.data)
            guard let payloadData = entries.first(where: { $0.path == "conversation.json" })?.data else {
                throw ChatTransferError.missingConversationPayload
            }
            return payloadData
        }
    }

    nonisolated private static func writeDataIfNeeded(_ data: Data, to url: URL) throws {
        if let existingData = try? Data(contentsOf: url), existingData == data {
            return
        }
        try data.write(to: url, options: .atomic)
    }

    nonisolated private static func removeChatArtifacts(conversationID: UUID, in chatsDirectory: URL, fileManager: FileManager) {
        let folderURL = chatsDirectory.appending(path: conversationID.uuidString, directoryHint: .isDirectory)
        if fileManager.fileExists(atPath: folderURL.path) {
            try? fileManager.removeItem(at: folderURL)
        }

        let archiveURL = chatsDirectory.appending(path: "\(conversationID.uuidString).ncc")
        if fileManager.fileExists(atPath: archiveURL.path) {
            try? fileManager.removeItem(at: archiveURL)
        }
    }

    nonisolated private static func syncStateURL(
        directories: SyncDirectories,
        visibleMirrorDirectories: VisibleMirrorDirectories?
    ) -> URL {
        let baseConfigDirectory = visibleMirrorDirectories?.config ?? directories.config
        return baseConfigDirectory.appending(path: "chat-sync-state.json")
    }

    nonisolated private static func loadChatSyncState(from url: URL) -> ICloudChatSyncState {
        guard let data = try? Data(contentsOf: url) else {
            return ICloudChatSyncState(knownDocuments: [])
        }
        guard let jsonObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = jsonObject["knownDocuments"] as? [[String: Any]] else {
            return ICloudChatSyncState(knownDocuments: [])
        }
        let formatter = ISO8601DateFormatter()
        let entries = items.compactMap { item -> ICloudChatSyncState.Entry? in
            guard let conversationIDString = item["conversationID"] as? String,
                  let conversationID = UUID(uuidString: conversationIDString),
                  let updatedAtString = item["updatedAt"] as? String,
                  let updatedAt = formatter.date(from: updatedAtString) else {
                return nil
            }
            return ICloudChatSyncState.Entry(conversationID: conversationID, updatedAt: updatedAt)
        }
        return ICloudChatSyncState(knownDocuments: entries)
    }

    nonisolated private static func writeChatSyncState(_ state: ICloudChatSyncState, to url: URL) throws {
        let formatter = ISO8601DateFormatter()
        let payload: [String: Any] = [
            "knownDocuments": state.knownDocuments.map {
                [
                    "conversationID": $0.conversationID.uuidString,
                    "updatedAt": formatter.string(from: $0.updatedAt)
                ]
            }
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        try writeDataIfNeeded(data, to: url)
    }

    nonisolated private static func loadRemoteChatTombstones(
        from directory: URL,
        fileManager: FileManager
    ) throws -> [UUID: ICloudRemoteChatTombstone] {
        let urls = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        let formatter = ISO8601DateFormatter()
        var result: [UUID: ICloudRemoteChatTombstone] = [:]
        for url in urls where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let jsonObject = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let conversationIDString = jsonObject["conversationID"] as? String,
                  let conversationID = UUID(uuidString: conversationIDString),
                  let deletedAtString = jsonObject["deletedAt"] as? String,
                  let deletedAt = formatter.date(from: deletedAtString) else {
                continue
            }
            let current = result[conversationID]
            if current == nil || current!.deletedAt < deletedAt {
                result[conversationID] = ICloudRemoteChatTombstone(
                    conversationID: conversationID,
                    deletedAt: deletedAt,
                    url: url
                )
            }
        }
        return result
    }

    nonisolated private static func writeChatTombstone(_ record: ICloudChatTombstoneRecord, to url: URL) throws {
        let formatter = ISO8601DateFormatter()
        let payload: [String: Any] = [
            "conversationID": record.conversationID.uuidString,
            "deletedAt": formatter.string(from: record.deletedAt)
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
        try writeDataIfNeeded(data, to: url)
    }

    private static func currentLocalSummary(
        conversationID: UUID,
        modelContainer: ModelContainer
    ) async throws -> SyncedChatDocumentSummary? {
        try await MainActor.run {
            let context = ModelContext(modelContainer)
            let descriptor = FetchDescriptor<Conversation>(predicate: #Predicate { $0.id == conversationID })
            guard let conversation = try context.fetch(descriptor).first else {
                return nil
            }
            return SyncedChatDocumentSummary(
                conversationID: conversation.id,
                updatedAt: conversation.updatedAt,
                folderName: conversation.id.uuidString
            )
        }
    }

    nonisolated private static func decodeChatArchivePayload(from data: Data) async throws -> ChatArchivePayload {
        try await MainActor.run {
            try ChatArchiveCoders.decoder.decode(ChatArchivePayload.self, from: data)
        }
    }
}
