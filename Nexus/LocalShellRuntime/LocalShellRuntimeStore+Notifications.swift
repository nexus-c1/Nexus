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


extension LocalShellRuntimeStore {
    func handleEmbeddedRuntimeOutput(_ notification: Notification) {
        guard
            let sessionIdentifier = notification.userInfo?[EmbeddedLocalShellRuntimeSessionIDKey] as? String,
            let sessionID = UUID(uuidString: sessionIdentifier),
            let outputData = notification.userInfo?[EmbeddedLocalShellRuntimeOutputDataKey] as? Data
        else {
            return
        }

        let chunk = String(data: outputData, encoding: .utf8)
            ?? String(data: outputData, encoding: .isoLatin1)
            ?? String(decoding: outputData, as: UTF8.self)

        for location in LocalShellRuntimeStorageLocation.allCases where currentArchive(for: location).sessions.contains(where: { $0.id == sessionID }) {
            appendTerminalOutput(chunk, to: sessionID, storageLocation: location, outputLimit: max(currentArchive(for: location).sessions.first(where: { $0.id == sessionID })?.terminalTranscriptValue.count ?? 0, 20000))
            break
        }
    }

    func handleEmbeddedRuntimeExit(_ notification: Notification) {
        guard
            let sessionIdentifier = notification.userInfo?[EmbeddedLocalShellRuntimeSessionIDKey] as? String,
            let sessionID = UUID(uuidString: sessionIdentifier),
            let exitStatus = notification.userInfo?[EmbeddedLocalShellRuntimeExitStatusKey] as? NSNumber
        else {
            return
        }

        for location in LocalShellRuntimeStorageLocation.allCases where currentArchive(for: location).sessions.contains(where: { $0.id == sessionID }) {
            handleSessionExit(sessionID: sessionID, storageLocation: location, exitCode: exitStatus.int32Value)
            break
        }
    }
}
