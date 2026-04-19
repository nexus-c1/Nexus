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
    func publishArchive(for location: LocalShellRuntimeStorageLocation) {
        let archive = currentArchive(for: location)
        activeStorageLocation = location
        activeSessionID = archive.activeSessionID
        sessions = archive.sessions.sorted { lhs, rhs in
            lhs.updatedAt > rhs.updatedAt
        }
        iCloudIsAvailable = (try? ubiquityContainerRootURL()) != nil
    }

    func ensureArchiveLoaded(for location: LocalShellRuntimeStorageLocation) throws {
        if archives[location] != nil {
            iCloudIsAvailable = (try? ubiquityContainerRootURL()) != nil
            return
        }

        iCloudIsAvailable = (try? ubiquityContainerRootURL()) != nil
        let url = try archiveURL(for: location)
        guard fileManager.fileExists(atPath: url.path) else {
            archives[location] = .empty
            return
        }

        let data = try Data(contentsOf: url)
        if data.isEmpty {
            archives[location] = .empty
        } else {
            archives[location] = try JSONDecoder.localShellRuntimeDecoder.decode(LocalShellRuntimeArchive.self, from: data)
        }
    }

    func currentArchive(for location: LocalShellRuntimeStorageLocation) -> LocalShellRuntimeArchive {
        archives[location] ?? .empty
    }

    func mutateArchive(
        for location: LocalShellRuntimeStorageLocation,
        _ transform: (inout LocalShellRuntimeArchive) -> Void
    ) {
        var archive = archives[location] ?? .empty
        transform(&archive)
        archives[location] = archive
    }

    func saveArchive(for location: LocalShellRuntimeStorageLocation) throws {
        try ensureDirectoryExists(for: location)
        let data = try JSONEncoder.localShellRuntimeEncoder.encode(currentArchive(for: location))
        try data.write(to: try archiveURL(for: location), options: [.atomic])
    }

    func ensureDirectoryExists(for location: LocalShellRuntimeStorageLocation) throws {
        let url = try storageDirectoryURL(for: location)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func storageDirectoryURL(for location: LocalShellRuntimeStorageLocation) throws -> URL {
        switch location {
        case .local:
            let baseURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            return baseURL.appending(path: "LocalShellRuntime", directoryHint: .isDirectory)
        case .iCloud:
            let root = try ubiquityContainerRootURL()
            return root
                .appending(path: "Documents", directoryHint: .isDirectory)
                .appending(path: "LocalShellRuntime", directoryHint: .isDirectory)
        }
    }


    func archiveURL(for location: LocalShellRuntimeStorageLocation) throws -> URL {
        try storageDirectoryURL(for: location)
            .appending(path: "archive.json", directoryHint: .notDirectory)
    }

    func ubiquityContainerRootURL() throws -> URL {
        guard let root = fileManager.url(forUbiquityContainerIdentifier: nil) else {
            throw LocalShellRuntimeError.iCloudUnavailable
        }
        return root
    }

    func normalizeWorkingDirectory(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "/"
        }
        return resolveDirectoryPath(trimmed, relativeTo: "/")
    }

    func resolveDirectoryPath(_ path: String, relativeTo baseDirectory: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "/"
        }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed).standardizedFileURL.path
        }
        return URL(fileURLWithPath: trimmed, relativeTo: URL(fileURLWithPath: baseDirectory, isDirectory: true))
            .standardizedFileURL
            .path
    }

    func trimmedOutput(_ output: String, limit: Int) -> String {
        guard output.count > limit else {
            return output
        }
        let suffix = output.suffix(limit)
        return AppLocalization.string("… output truncated …\n", default: "… output truncated …\n") + suffix
    }

    func trimForRead(_ output: String, maxCharacters: Int) -> String {
        guard maxCharacters > 0, output.count > maxCharacters else {
            return output
        }
        return String(output.suffix(maxCharacters))
    }

    func wrappedCommandInput(command: String, marker: String) -> String {
        let normalizedCommand = command.trimmingCharacters(in: .newlines)
        let lines = [
            "printf '__NEXUS_START__\(marker)__\\n'",
            normalizedCommand,
            "__nexus_status=$?",
            "printf '__NEXUS_PWD__\(marker)__%s\\n' \"$PWD\"",
            "printf '__NEXUS_EXIT__\(marker)__%d\\n' \"$__nexus_status\""
        ]
        return lines.joined(separator: "\n") + "\r"
    }

    func awaitCommandCompletion(
        marker: String,
        sessionID: UUID,
        startedCursor: Int,
        timeoutSeconds: Int,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) async throws -> LocalShellRuntimeCompletedCommand {
        let timeoutDeadline = Date().addingTimeInterval(TimeInterval(timeoutSeconds))
        let exitMarker = "__NEXUS_EXIT__\(marker)__"
        let pwdMarker = "__NEXUS_PWD__\(marker)__"
        let startMarker = "__NEXUS_START__\(marker)__"

        while Date() < timeoutDeadline {
            let session = try resolveSession(sessionID: sessionID, using: configuration)
            let transcript = String(session.terminalTranscriptValue.dropFirst(min(startedCursor, session.terminalTranscriptValue.count)))
            if transcript.contains(exitMarker) {
                let workingDirectory = extractMarkerValue(in: transcript, prefix: pwdMarker) ?? session.currentWorkingDirectory
                let exitCode = extractMarkerValue(in: transcript, prefix: exitMarker).flatMap(Int32.init)
                let rawOutput = commandOutputSegment(
                    in: transcript,
                    startMarker: startMarker,
                    pwdMarker: pwdMarker,
                    exitMarker: exitMarker
                )
                let cleanedOutput = sanitizeTerminalTextForModel(rawOutput)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return LocalShellRuntimeCompletedCommand(
                    rawOutput: rawOutput,
                    cleanedOutput: cleanedOutput,
                    exitCode: exitCode,
                    workingDirectory: workingDirectory,
                    didTimeOut: false
                )
            }
            try await Task.sleep(for: .milliseconds(100))
        }

        let session = try resolveSession(sessionID: sessionID, using: configuration)
        let transcript = String(session.terminalTranscriptValue.dropFirst(min(startedCursor, session.terminalTranscriptValue.count)))
        let cleanedOutput = sanitizeTerminalTextForModel(transcript)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return LocalShellRuntimeCompletedCommand(
            rawOutput: transcript,
            cleanedOutput: cleanedOutput,
            exitCode: nil,
            workingDirectory: session.currentWorkingDirectory,
            didTimeOut: true
        )
    }

    func commandOutputSegment(
        in transcript: String,
        startMarker: String,
        pwdMarker: String,
        exitMarker: String
    ) -> String {
        let segmentStart: String.Index
        if let startRange = transcript.range(of: startMarker) {
            segmentStart = transcript[startRange.upperBound...].firstIndex(of: "\n").map { transcript.index(after: $0) } ?? startRange.upperBound
        } else {
            segmentStart = transcript.startIndex
        }

        let remainder = transcript[segmentStart...]
        let segmentEnd = remainder.range(of: pwdMarker)?.lowerBound
            ?? remainder.range(of: exitMarker)?.lowerBound
            ?? transcript.endIndex
        return String(transcript[segmentStart..<segmentEnd])
    }

    func extractMarkerValue(in transcript: String, prefix: String) -> String? {
        guard let prefixRange = transcript.range(of: prefix) else {
            return nil
        }
        let suffix = transcript[prefixRange.upperBound...]
        let line = suffix.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        return String(line).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func sanitizeTerminalTextForModel(_ text: String) -> String {
        let scalarView = Array(text.unicodeScalars)
        var result = String.UnicodeScalarView()
        var index = 0

        while index < scalarView.count {
            let scalar = scalarView[index]
            if scalar == "\u{1B}" {
                index += 1
                guard index < scalarView.count else { break }
                let introducer = scalarView[index]
                if introducer == "[" {
                    index += 1
                    while index < scalarView.count {
                        let current = scalarView[index]
                        index += 1
                        if (0x40...0x7E).contains(current.value) {
                            break
                        }
                    }
                    continue
                }
                if introducer == "]" {
                    index += 1
                    while index < scalarView.count {
                        let current = scalarView[index]
                        index += 1
                        if current == "\u{07}" {
                            break
                        }
                        if current == "\u{1B}", index < scalarView.count, scalarView[index] == "\\" {
                            index += 1
                            break
                        }
                    }
                    continue
                }
                continue
            }
            if scalar == "\r" {
                index += 1
                continue
            }
            result.append(scalar)
            index += 1
        }

        return String(result)
    }

    func appendStartupLog(_ message: String) {
        startupLogLines.append(message)
        if startupLogLines.count > 80 {
            startupLogLines.removeFirst(startupLogLines.count - 80)
        }
        startupStatusMessage = message
        Self.logger.debug("\(message, privacy: .public)")
    }
}
