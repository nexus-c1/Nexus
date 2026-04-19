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


struct LocalShellRuntimeCompletedCommand: Sendable {
    let rawOutput: String
    let cleanedOutput: String
    let exitCode: Int32?
    let workingDirectory: String
    let didTimeOut: Bool
}

extension LocalShellRuntimeStore {
    func createSession(
        title: String? = nil,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) async throws -> LocalShellRuntimeSessionSnapshot {
        try ensureArchiveLoaded(for: configuration.storageLocation)

        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let session = LocalShellRuntimeSessionSnapshot(
            id: UUID(),
            title: trimmedTitle?.isEmpty == false
                ? trimmedTitle!
                : AppLocalization.format("Shell %lld", default: "Shell %lld", Int64(currentArchive(for: configuration.storageLocation).sessions.count + 1)),
            createdAt: .now,
            updatedAt: .now,
            currentWorkingDirectory: normalizeWorkingDirectory(configuration.defaultWorkingDirectory),
            commands: [],
            terminalTranscript: nil,
            terminalCursor: 0,
            sessionStateRawValue: LocalShellRuntimeSessionState.idle.rawValue,
            shellProcessID: nil
        )

        mutateArchive(for: configuration.storageLocation) { archive in
            archive.sessions.insert(session, at: 0)
            archive.activeSessionID = session.id
        }
        try saveArchive(for: configuration.storageLocation)
        publishArchive(for: configuration.storageLocation)
        return try await startSession(sessionID: session.id, using: configuration)
    }

    func startSession(
        sessionID: UUID?,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) async throws -> LocalShellRuntimeSessionSnapshot {
        try ensureArchiveLoaded(for: configuration.storageLocation)
        let resolvedSession = try resolveSession(sessionID: sessionID, using: configuration)
        if let existingTask = sessionStartTasks[resolvedSession.id] {
            return try await existingTask.value
        }
        let task = Task { @MainActor in
            try await self.performStartSession(
                sessionID: resolvedSession.id,
                using: configuration
            )
        }
        sessionStartTasks[resolvedSession.id] = task
        defer { sessionStartTasks[resolvedSession.id] = nil }
        return try await task.value
    }

    private func performStartSession(
        sessionID: UUID,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) async throws -> LocalShellRuntimeSessionSnapshot {
        do {
            try ensureArchiveLoaded(for: configuration.storageLocation)
            let session = try resolveSession(sessionID: sessionID, using: configuration)
            if liveSessions.contains(session.id) == false {
                appendStartupLog("Starting shell session \(session.title)")
                let rootfsPath = try await ensureEmbeddedLinuxRootfsReady(for: configuration.storageLocation)
                appendStartupLog("Booting embedded runtime")
                try EmbeddedLocalShellRuntimeManager.shared().bootIfNeeded(withRootPath: rootfsPath)
                appendStartupLog("Opening embedded shell PTY")
                let pid = try EmbeddedLocalShellRuntimeManager.shared().startSession(withIdentifier: session.id)
                liveSessions.insert(session.id)
                updateSession(session.id, storageLocation: configuration.storageLocation) { snapshot in
                    snapshot.sessionStateRawValue = LocalShellRuntimeSessionState.running.rawValue
                    snapshot.shellProcessID = pid.int32Value
                }
                appendStartupLog("Shell session started with PID \(pid.int32Value)")
            } else {
                updateSession(session.id, storageLocation: configuration.storageLocation) { snapshot in
                    snapshot.sessionStateRawValue = LocalShellRuntimeSessionState.running.rawValue
                }
                appendStartupLog("Reusing existing shell session \(session.title)")
            }
            try saveArchive(for: configuration.storageLocation)
            publishArchive(for: configuration.storageLocation)
            return try resolveSession(sessionID: session.id, using: configuration)
        } catch {
            appendStartupLog("Startup failed: \(error.localizedDescription)")
            throw error
        }
    }

    func sendInput(
        _ input: String,
        sessionID: UUID?,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) async throws -> LocalShellRuntimeSessionSnapshot {
        guard input.isEmpty == false else {
            throw LocalShellRuntimeError.emptyCommand
        }
        let session = try await startSession(sessionID: sessionID, using: configuration)
        guard liveSessions.contains(session.id) else {
            throw LocalShellRuntimeError.sessionUnavailable
        }
        try EmbeddedLocalShellRuntimeManager.shared().sendInput(input.data(using: .utf8) ?? Data(), toSessionWithIdentifier: session.id)
        updateSession(session.id, storageLocation: configuration.storageLocation) { snapshot in
            snapshot.updatedAt = .now
        }
        try saveArchive(for: configuration.storageLocation)
        publishArchive(for: configuration.storageLocation)
        return try resolveSession(sessionID: session.id, using: configuration)
    }

    func readTerminal(
        sessionID: UUID?,
        cursor: Int?,
        maxCharacters: Int?,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) throws -> LocalShellRuntimeTerminalReadResult {
        try ensureArchiveLoaded(for: configuration.storageLocation)
        let session = try resolveSession(sessionID: sessionID, using: configuration)
        let transcript = session.terminalTranscriptValue
        let startIndex = max(0, min(cursor ?? 0, transcript.count))
        let delta = String(transcript.dropFirst(startIndex))
        let sanitizedTranscript = sanitizeTerminalTextForModel(transcript)
        let sanitizedDelta = sanitizeTerminalTextForModel(delta)
        let limitedTranscript = trimForRead(sanitizedTranscript, maxCharacters: maxCharacters ?? configuration.maxOutputCharacters)
        let limitedDelta = trimForRead(sanitizedDelta, maxCharacters: maxCharacters ?? configuration.maxOutputCharacters)
        return LocalShellRuntimeTerminalReadResult(
            storageLocation: configuration.storageLocation,
            session: session,
            cursor: session.terminalCursorValue,
            delta: limitedDelta,
            transcript: limitedTranscript
        )
    }

    func interruptSession(
        sessionID: UUID?,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) async throws -> LocalShellRuntimeSessionSnapshot {
        let session = try await startSession(sessionID: sessionID, using: configuration)
        guard liveSessions.contains(session.id) else {
            throw LocalShellRuntimeError.sessionUnavailable
        }
        try EmbeddedLocalShellRuntimeManager.shared().interruptSession(withIdentifier: session.id)
        return try resolveSession(sessionID: session.id, using: configuration)
    }

    func resizeSession(
        sessionID: UUID?,
        columns: Int,
        rows: Int,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) async throws -> LocalShellRuntimeSessionSnapshot {
        let session = try await startSession(sessionID: sessionID, using: configuration)
        guard liveSessions.contains(session.id) else {
            throw LocalShellRuntimeError.sessionUnavailable
        }
        try EmbeddedLocalShellRuntimeManager.shared().resizeSession(withIdentifier: session.id, columns: columns, rows: rows)
        return try resolveSession(sessionID: session.id, using: configuration)
    }

    func terminateSession(
        sessionID: UUID?,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) async throws -> LocalShellRuntimeSessionSnapshot {
        try ensureArchiveLoaded(for: configuration.storageLocation)
        let session = try resolveSession(sessionID: sessionID, using: configuration)
        try? EmbeddedLocalShellRuntimeManager.shared().terminateSession(withIdentifier: session.id)
        liveSessions.remove(session.id)
        updateSession(session.id, storageLocation: configuration.storageLocation) { snapshot in
            snapshot.sessionStateRawValue = LocalShellRuntimeSessionState.terminated.rawValue
            snapshot.updatedAt = .now
        }
        try saveArchive(for: configuration.storageLocation)
        publishArchive(for: configuration.storageLocation)
        return try resolveSession(sessionID: session.id, using: configuration)
    }

    func deleteSession(
        sessionID: UUID,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) async throws {
        try ensureArchiveLoaded(for: configuration.storageLocation)
        if liveSessions.contains(sessionID) {
            try? EmbeddedLocalShellRuntimeManager.shared().terminateSession(withIdentifier: sessionID)
            liveSessions.remove(sessionID)
        }
        mutateArchive(for: configuration.storageLocation) { archive in
            archive.sessions.removeAll { $0.id == sessionID }
            if archive.activeSessionID == sessionID {
                archive.activeSessionID = archive.sessions.first?.id
            }
        }
        try saveArchive(for: configuration.storageLocation)
        publishArchive(for: configuration.storageLocation)
        appendStartupLog("Deleted shell session \(sessionID.uuidString)")
    }

    func clearStartupLogs() {
        startupLogLines = []
        startupStatusMessage = nil
    }

    func clearTranscript(
        sessionID: UUID?,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) throws -> LocalShellRuntimeSessionSnapshot {
        try ensureArchiveLoaded(for: configuration.storageLocation)
        let session = try resolveSession(sessionID: sessionID, using: configuration)
        updateSession(session.id, storageLocation: configuration.storageLocation) { snapshot in
            snapshot.terminalTranscript = ""
            snapshot.terminalCursor = 0
            snapshot.updatedAt = .now
        }
        try saveArchive(for: configuration.storageLocation)
        publishArchive(for: configuration.storageLocation)
        return try resolveSession(sessionID: session.id, using: configuration)
    }

    func runCommand(
        _ command: String,
        sessionID: UUID?,
        waitForExit: Bool,
        timeoutSeconds: Int?,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) async throws -> LocalShellRuntimeCommandResult {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else {
            throw LocalShellRuntimeError.emptyCommand
        }
        let session = try await startSession(sessionID: sessionID, using: configuration)
        let startedAt = Date()
        let commandID = UUID()
        let commandRecord = LocalShellRuntimeCommandSnapshot(
            id: commandID,
            command: trimmed,
            workingDirectory: session.currentWorkingDirectory,
            createdAt: startedAt,
            startedAt: startedAt,
            endedAt: nil,
            status: .running,
            output: "",
            exitCode: nil,
            errorMessage: nil
        )
        updateSession(session.id, storageLocation: configuration.storageLocation) { snapshot in
            snapshot.commands.insert(commandRecord, at: 0)
            snapshot.updatedAt = .now
        }
        try saveArchive(for: configuration.storageLocation)
        publishArchive(for: configuration.storageLocation)

        let marker = "NEXUS_CMD_\(commandID.uuidString.replacingOccurrences(of: "-", with: "_"))"
        let wrappedInput = wrappedCommandInput(command: command, marker: marker)
        let initialCursor = session.terminalCursorValue
        _ = try await sendInput(wrappedInput, sessionID: session.id, using: configuration)

        let resolvedTimeout = max(timeoutSeconds ?? configuration.timeoutSeconds, 1)
        let completion = if waitForExit {
            try await awaitCommandCompletion(
                marker: marker,
                sessionID: session.id,
                startedCursor: initialCursor,
                timeoutSeconds: resolvedTimeout,
                using: configuration
            )
        } else {
            LocalShellRuntimeCompletedCommand(
                rawOutput: "",
                cleanedOutput: "",
                exitCode: nil,
                workingDirectory: session.currentWorkingDirectory,
                didTimeOut: false
            )
        }

        updateSession(session.id, storageLocation: configuration.storageLocation) { snapshot in
            guard let commandIndex = snapshot.commands.firstIndex(where: { $0.id == commandID }) else {
                return
            }
            snapshot.commands[commandIndex].output = completion.cleanedOutput
            snapshot.commands[commandIndex].exitCode = completion.exitCode
            snapshot.commands[commandIndex].endedAt = waitForExit ? .now : nil
            snapshot.commands[commandIndex].status = if waitForExit {
                if completion.didTimeOut {
                    .failed
                } else if let exitCode = completion.exitCode, exitCode != 0 {
                    .failed
                } else {
                    .completed
                }
            } else {
                .running
            }
            if completion.didTimeOut {
                snapshot.commands[commandIndex].errorMessage = AppLocalization.string(
                    "The shell command timed out before completion.",
                    default: "The shell command timed out before completion."
                )
            } else {
                snapshot.commands[commandIndex].errorMessage = nil
            }
            if completion.workingDirectory.isEmpty == false {
                snapshot.currentWorkingDirectory = completion.workingDirectory
            }
            snapshot.updatedAt = .now
        }
        try saveArchive(for: configuration.storageLocation)
        publishArchive(for: configuration.storageLocation)

        let updatedSession = try resolveSession(sessionID: session.id, using: configuration)
        let latestCommand = updatedSession.commands.first(where: { $0.id == commandID }) ?? commandRecord
        return LocalShellRuntimeCommandResult(
            storageLocation: configuration.storageLocation,
            session: updatedSession,
            command: latestCommand
        )
    }

    func snapshot(
        sessionID: UUID?,
        commandID: UUID?,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) throws -> LocalShellRuntimeSnapshotResult {
        try ensureArchiveLoaded(for: configuration.storageLocation)
        let archive = currentArchive(for: configuration.storageLocation)
        let resolvedSessionID = sessionID ?? archive.activeSessionID
        let resolvedSession = resolvedSessionID.flatMap { id in
            archive.sessions.first(where: { $0.id == id })
        }
        let resolvedCommand = commandID.flatMap { id in
            resolvedSession?.commands.first(where: { $0.id == id })
                ?? archive.sessions.lazy.compactMap { session in
                    session.commands.first(where: { $0.id == id })
                }.first
        } ?? resolvedSession?.commands.first

        return LocalShellRuntimeSnapshotResult(
            storageLocation: configuration.storageLocation,
            activeSessionID: archive.activeSessionID,
            sessions: archive.sessions,
            session: resolvedSession,
            command: resolvedCommand
        )
    }

    func terminateCommand(
        commandID: UUID,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) async throws -> LocalShellRuntimeCommandResult {
        try ensureArchiveLoaded(for: configuration.storageLocation)
        let archive = currentArchive(for: configuration.storageLocation)
        guard let session = archive.sessions.first(where: { session in
            session.commands.contains(where: { $0.id == commandID })
        }) else {
            throw LocalShellRuntimeError.commandUnavailable
        }
        let terminatedSession = try await terminateSession(sessionID: session.id, using: configuration)
        let command = terminatedSession.commands.first(where: { $0.id == commandID })
            ?? LocalShellRuntimeCommandSnapshot(
                id: commandID,
                command: "",
                workingDirectory: terminatedSession.currentWorkingDirectory,
                createdAt: .now,
                startedAt: .now,
                endedAt: .now,
                status: .cancelled,
                output: "",
                exitCode: nil,
                errorMessage: nil
            )
        return LocalShellRuntimeCommandResult(
            storageLocation: configuration.storageLocation,
            session: terminatedSession,
            command: command
        )
    }

    func transferArchive(
        from source: LocalShellRuntimeStorageLocation,
        to destination: LocalShellRuntimeStorageLocation,
        activateDestination: Bool
    ) async throws {
        try ensureArchiveLoaded(for: source)
        let archive = currentArchive(for: source)
        try ensureDirectoryExists(for: destination)
        let data = try JSONEncoder.localShellRuntimeEncoder.encode(archive)
        try data.write(to: archiveURL(for: destination), options: [.atomic])
        let sourceRootfsURL = try embeddedRootfsDirectoryURL(for: source)
        let destinationRootfsURL = try embeddedRootfsDirectoryURL(for: destination)
        if fileManager.fileExists(atPath: sourceRootfsURL.path) {
            if fileManager.fileExists(atPath: destinationRootfsURL.path) {
                try fileManager.removeItem(at: destinationRootfsURL)
            }
            try fileManager.copyItem(at: sourceRootfsURL, to: destinationRootfsURL)
        }
        archives[destination] = archive
        if activateDestination {
            publishArchive(for: destination)
        }
    }

    private func handleDirectoryChangeCommandIfNeeded(
        _ command: String,
        sessionID: UUID,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) throws -> LocalShellRuntimeSessionSnapshot? {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed == "cd" || trimmed.hasPrefix("cd ") else {
            return nil
        }

        let targetArgument = trimmed == "cd"
            ? ""
            : String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        let currentSession = try resolveSession(sessionID: sessionID, using: configuration)
        let targetDirectory = resolveDirectoryPath(
            targetArgument,
            relativeTo: currentSession.currentWorkingDirectory
        )

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: targetDirectory, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw LocalShellRuntimeError.invalidWorkingDirectory(targetDirectory)
        }

        let normalizedDirectory = normalizeWorkingDirectory(targetDirectory)
        let commandRecord = LocalShellRuntimeCommandSnapshot(
            id: UUID(),
            command: trimmed,
            workingDirectory: currentSession.currentWorkingDirectory,
            createdAt: .now,
            startedAt: .now,
            endedAt: .now,
            status: .completed,
            output: normalizedDirectory,
            exitCode: 0,
            errorMessage: nil
        )

        mutateArchive(for: configuration.storageLocation) { archive in
            guard let sessionIndex = archive.sessions.firstIndex(where: { $0.id == sessionID }) else {
                return
            }
            archive.sessions[sessionIndex].currentWorkingDirectory = normalizedDirectory
            archive.sessions[sessionIndex].updatedAt = .now
            archive.sessions[sessionIndex].commands.insert(commandRecord, at: 0)
            archive.activeSessionID = sessionID
        }
        try saveArchive(for: configuration.storageLocation)
        return currentArchive(for: configuration.storageLocation).sessions.first(where: { $0.id == sessionID })
    }

    func resolveSession(
        sessionID: UUID?,
        using configuration: LocalShellRuntimeExecutionConfiguration
    ) throws -> LocalShellRuntimeSessionSnapshot {
        let archive = currentArchive(for: configuration.storageLocation)
        if let sessionID,
           let session = archive.sessions.first(where: { $0.id == sessionID }) {
            return session
        }
        if let activeSessionID = archive.activeSessionID,
           let session = archive.sessions.first(where: { $0.id == activeSessionID }) {
            return session
        }
        let workingDirectory = normalizeWorkingDirectory(configuration.defaultWorkingDirectory)
        let session = LocalShellRuntimeSessionSnapshot(
            id: UUID(),
            title: AppLocalization.string("Shell", default: "Shell"),
            createdAt: .now,
            updatedAt: .now,
            currentWorkingDirectory: workingDirectory,
            commands: [],
            terminalTranscript: nil,
            terminalCursor: 0,
            sessionStateRawValue: LocalShellRuntimeSessionState.idle.rawValue,
            shellProcessID: nil
        )
        mutateArchive(for: configuration.storageLocation) { archive in
            archive.sessions.insert(session, at: 0)
            archive.activeSessionID = session.id
        }
        try saveArchive(for: configuration.storageLocation)
        publishArchive(for: configuration.storageLocation)
        return session
    }

    func appendOutput(
        _ chunk: String,
        to commandID: UUID,
        in sessionID: UUID,
        storageLocation: LocalShellRuntimeStorageLocation,
        outputLimit: Int
    ) {
        guard chunk.isEmpty == false else {
            return
        }
        mutateArchive(for: storageLocation) { archive in
            guard let sessionIndex = archive.sessions.firstIndex(where: { $0.id == sessionID }),
                  let commandIndex = archive.sessions[sessionIndex].commands.firstIndex(where: { $0.id == commandID }) else {
                return
            }
            archive.sessions[sessionIndex].commands[commandIndex].output = trimmedOutput(
                archive.sessions[sessionIndex].commands[commandIndex].output + chunk,
                limit: outputLimit
            )
            archive.sessions[sessionIndex].updatedAt = .now
        }
        publishArchive(for: storageLocation)
    }

    func appendTerminalOutput(
        _ chunk: String,
        to sessionID: UUID,
        storageLocation: LocalShellRuntimeStorageLocation,
        outputLimit: Int
    ) {
        guard chunk.isEmpty == false else {
            return
        }
        updateSession(sessionID, storageLocation: storageLocation) { snapshot in
            let transcript = trimmedOutput(snapshot.terminalTranscriptValue + chunk, limit: outputLimit)
            snapshot.terminalTranscript = transcript
            snapshot.terminalCursor = transcript.count
            snapshot.sessionStateRawValue = LocalShellRuntimeSessionState.running.rawValue
            snapshot.updatedAt = .now
        }
        try? saveArchive(for: storageLocation)
        publishArchive(for: storageLocation)
    }

    func handleSessionExit(
        sessionID: UUID,
        storageLocation: LocalShellRuntimeStorageLocation,
        exitCode: Int32
    ) {
#if os(macOS)
        liveSessions.remove(sessionID)
#endif
        updateSession(sessionID, storageLocation: storageLocation) { snapshot in
            snapshot.sessionStateRawValue = exitCode == 0
                ? LocalShellRuntimeSessionState.terminated.rawValue
                : LocalShellRuntimeSessionState.failed.rawValue
            snapshot.updatedAt = .now
        }
        try? saveArchive(for: storageLocation)
        publishArchive(for: storageLocation)
    }

    func updateSession(
        _ sessionID: UUID,
        storageLocation: LocalShellRuntimeStorageLocation,
        mutate: (inout LocalShellRuntimeSessionSnapshot) -> Void
    ) {
        mutateArchive(for: storageLocation) { archive in
            guard let sessionIndex = archive.sessions.firstIndex(where: { $0.id == sessionID }) else {
                return
            }
            mutate(&archive.sessions[sessionIndex])
            archive.activeSessionID = sessionID
        }
    }

    func finishCommand(
        commandID: UUID,
        sessionID: UUID,
        storageLocation: LocalShellRuntimeStorageLocation,
        status: LocalShellRuntimeCommandStatus,
        exitCode: Int32?,
        errorMessage: String? = nil
    ) {
        mutateArchive(for: storageLocation) { archive in
            guard let sessionIndex = archive.sessions.firstIndex(where: { $0.id == sessionID }),
                  let commandIndex = archive.sessions[sessionIndex].commands.firstIndex(where: { $0.id == commandID }) else {
                return
            }
            archive.sessions[sessionIndex].commands[commandIndex].status = status
            archive.sessions[sessionIndex].commands[commandIndex].endedAt = .now
            archive.sessions[sessionIndex].commands[commandIndex].exitCode = exitCode
            if let errorMessage,
               errorMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                archive.sessions[sessionIndex].commands[commandIndex].errorMessage = errorMessage
            }
            archive.sessions[sessionIndex].updatedAt = .now
            archive.activeSessionID = sessionID
        }
        try? saveArchive(for: storageLocation)
        publishArchive(for: storageLocation)
    }

}
