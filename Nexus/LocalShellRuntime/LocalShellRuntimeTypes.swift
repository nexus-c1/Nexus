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

enum LocalShellRuntimeStorageLocation: String, CaseIterable, Sendable, Codable {
    case local
    case iCloud

    var displayName: String {
        switch self {
        case .local:
            AppLocalization.string("On My Device", default: "On My Device")
        case .iCloud:
            AppLocalization.string("iCloud", default: "iCloud")
        }
    }
}

enum LocalShellRuntimeCommandStatus: String, Sendable, Codable {
    case running
    case completed
    case failed
    case cancelled

    var displayName: String {
        switch self {
        case .running:
            AppLocalization.string("Running", default: "Running")
        case .completed:
            AppLocalization.string("Completed", default: "Completed")
        case .failed:
            AppLocalization.string("Failed", default: "Failed")
        case .cancelled:
            AppLocalization.string("Cancelled", default: "Cancelled")
        }
    }
}

enum LocalShellRuntimeSessionState: String, Sendable, Codable {
    case idle
    case running
    case terminated
    case failed

    var displayName: String {
        switch self {
        case .idle:
            AppLocalization.string("Idle", default: "Idle")
        case .running:
            AppLocalization.string("Running", default: "Running")
        case .terminated:
            AppLocalization.string("Terminated", default: "Terminated")
        case .failed:
            AppLocalization.string("Failed", default: "Failed")
        }
    }
}

struct LocalShellRuntimeExecutionConfiguration: Sendable {
    let storageLocation: LocalShellRuntimeStorageLocation
    let defaultWorkingDirectory: String
    let timeoutSeconds: Int
    let maxOutputCharacters: Int
}

struct LocalShellRuntimeCommandSnapshot: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var command: String
    var workingDirectory: String
    var createdAt: Date
    var startedAt: Date
    var endedAt: Date?
    var status: LocalShellRuntimeCommandStatus
    var output: String
    var exitCode: Int32?
    var errorMessage: String?
}

struct LocalShellRuntimeSessionSnapshot: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var currentWorkingDirectory: String
    var commands: [LocalShellRuntimeCommandSnapshot]
    var terminalTranscript: String?
    var terminalCursor: Int?
    var sessionStateRawValue: String?
    var shellProcessID: Int32?

    var terminalTranscriptValue: String {
        terminalTranscript ?? ""
    }

    var terminalCursorValue: Int {
        terminalCursor ?? terminalTranscriptValue.count
    }

    var sessionState: LocalShellRuntimeSessionState {
        LocalShellRuntimeSessionState(rawValue: sessionStateRawValue ?? "") ?? .idle
    }
}

struct LocalShellRuntimeArchive: Codable, Sendable {
    var sessions: [LocalShellRuntimeSessionSnapshot]
    var activeSessionID: UUID?

    static let empty = LocalShellRuntimeArchive(sessions: [], activeSessionID: nil)
}

struct LocalShellRuntimeCommandResult: Sendable {
    let storageLocation: LocalShellRuntimeStorageLocation
    let session: LocalShellRuntimeSessionSnapshot
    let command: LocalShellRuntimeCommandSnapshot
}

struct LocalShellRuntimeSnapshotResult: Sendable {
    let storageLocation: LocalShellRuntimeStorageLocation
    let activeSessionID: UUID?
    let sessions: [LocalShellRuntimeSessionSnapshot]
    let session: LocalShellRuntimeSessionSnapshot?
    let command: LocalShellRuntimeCommandSnapshot?
}

struct LocalShellRuntimeTerminalReadResult: Sendable {
    let storageLocation: LocalShellRuntimeStorageLocation
    let session: LocalShellRuntimeSessionSnapshot
    let cursor: Int
    let delta: String
    let transcript: String
}

enum LocalShellRuntimeError: LocalizedError {
    case unavailableOnCurrentPlatform
    case embeddedRuntimeUnavailable
    case emptyCommand
    case sessionUnavailable
    case commandUnavailable
    case invalidWorkingDirectory(String)
    case iCloudUnavailable

    var errorDescription: String? {
        switch self {
        case .unavailableOnCurrentPlatform:
            return AppLocalization.string(
                "Local Shell Runtime is unavailable on this platform in the current build.",
                default: "Local Shell Runtime is unavailable on this platform in the current build."
            )
        case .embeddedRuntimeUnavailable:
            return AppLocalization.string(
                "The Local Shell Runtime session backend is unavailable in the current build.",
                default: "The Local Shell Runtime session backend is unavailable in the current build."
            )
        case .emptyCommand:
            return AppLocalization.string("The shell command was empty.", default: "The shell command was empty.")
        case .sessionUnavailable:
            return AppLocalization.string("The requested shell session could not be found.", default: "The requested shell session could not be found.")
        case .commandUnavailable:
            return AppLocalization.string("The requested shell command could not be found.", default: "The requested shell command could not be found.")
        case .invalidWorkingDirectory(let path):
            return AppLocalization.format(
                "The working directory is invalid: %@",
                default: "The working directory is invalid: %@",
                path
            )
        case .iCloudUnavailable:
            return AppLocalization.string(
                "iCloud storage for Local Shell Runtime is unavailable right now.",
                default: "iCloud storage for Local Shell Runtime is unavailable right now."
            )
        }
    }
}

struct TarHeader {
    let path: String
    let mode: UInt16
    let size: UInt64
    let typeFlag: Character
    let linkName: String

    nonisolated init(data: Data) throws {
        guard data.count == 512 else {
            throw LocalShellRuntimeError.embeddedRuntimeUnavailable
        }

        func string(from range: Range<Int>) -> String {
            let field = data.subdata(in: range)
            let bytes = field.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }

        func octalUInt64(from range: Range<Int>) -> UInt64 {
            let text = string(from: range).trimmingCharacters(in: .whitespaces)
            return UInt64(text, radix: 8) ?? 0
        }

        let name = string(from: 0..<100)
        let prefix = string(from: 345..<500)
        path = prefix.isEmpty ? name : "\(prefix)/\(name)"
        mode = UInt16(octalUInt64(from: 100..<108))
        size = octalUInt64(from: 124..<136)
        let typeValue = data[156]
        typeFlag = typeValue == 0 ? "\0" : Character(UnicodeScalar(typeValue))
        linkName = string(from: 157..<257)
    }
}

extension JSONEncoder {
    static var localShellRuntimeEncoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    static var localShellRuntimeDecoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
