import Foundation
import Combine
import SwiftUI
import SQLite3
#if canImport(Compression)
import Compression
#endif
#if canImport(Darwin)
import Darwin
#endif
import OSLog

#if canImport(Darwin)
struct EmbeddedIshStat {
    var mode: UInt32
    var uid: UInt32
    var gid: UInt32
    var rdev: UInt32
}

struct EmbeddedImportedSymlink {
    var target: String
    var uid: UInt32
    var gid: UInt32
}

nonisolated(unsafe) let embeddedSQLiteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
#endif

@MainActor
final class LocalShellRuntimeStore: ObservableObject {
    static let shared = LocalShellRuntimeStore()
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Nexus", category: "LocalShellRuntime")

    @Published var activeStorageLocation: LocalShellRuntimeStorageLocation = .local
    @Published var sessions: [LocalShellRuntimeSessionSnapshot] = []
    @Published var activeSessionID: UUID?
    @Published var iCloudIsAvailable = false
    @Published var lastErrorMessage: String?
    @Published var startupLogLines: [String] = []
    @Published var startupStatusMessage: String?

    var archives: [LocalShellRuntimeStorageLocation: LocalShellRuntimeArchive] = [:]
    let fileManager = FileManager.default
    var liveSessions: Set<UUID> = []
    var rootfsPreparationTasks: [LocalShellRuntimeStorageLocation: Task<String, Error>] = [:]
    var sessionStartTasks: [UUID: Task<LocalShellRuntimeSessionSnapshot, Error>] = [:]

    init() {
        let center = NotificationCenter.default
        center.addObserver(
            forName: .EmbeddedLocalShellRuntimeDidProduceOutput,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.handleEmbeddedRuntimeOutput(notification)
            }
        }
        center.addObserver(
            forName: .EmbeddedLocalShellRuntimeDidExit,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.handleEmbeddedRuntimeExit(notification)
            }
        }
    }

    func reload(using configuration: LocalShellRuntimeExecutionConfiguration) async {
        do {
            try ensureArchiveLoaded(for: configuration.storageLocation)
            publishArchive(for: configuration.storageLocation)
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

}
