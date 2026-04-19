import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct LocalShellRuntimeTool: Tool {
    let name = AgentToolName.localShellRuntime.rawValue
    let bridge: AppToolBridge

    var description: String {
        AppLocalization.string(
            "Run one-shot local shell commands or drive interactive local shell sessions, read terminal output, interrupt a session, and stop a session.",
            default: "Run one-shot local shell commands or drive interactive local shell sessions, read terminal output, interrupt a session, and stop a session."
        )
    }

    @Generable
    struct Arguments {
        @Guide(description: "Action to perform: run_command for simple commands, or create_session, send_input, read_terminal, list_sessions, interrupt_session, or terminate_session for interactive use")
        var action: String

        @Guide(description: "Shell command to execute when action is run_command")
        var command: String?

        @Guide(description: "Text to send into the interactive shell session when action is send_input")
        var input: String?

        @Guide(description: "Existing shell session identifier")
        var sessionID: String?

        @Guide(description: "Existing terminal cursor offset to read from")
        var cursor: Int?

        @Guide(description: "Maximum number of characters to return from the terminal")
        var maxCharacters: Int?

        @Guide(description: "Optional title when creating a shell session")
        var title: String?

        @Guide(description: "Whether run_command should wait for command completion before returning")
        var waitForExit: Bool?

        @Guide(description: "Optional timeout in seconds for run_command")
        var timeoutSeconds: Int?
    }

    func call(arguments: Arguments) async throws -> String {
        let requestObject: [String: Any] = [
            "action": arguments.action,
            "command": arguments.command as Any,
            "input": arguments.input as Any,
            "sessionID": arguments.sessionID as Any,
            "cursor": arguments.cursor as Any,
            "maxCharacters": arguments.maxCharacters as Any,
            "title": arguments.title as Any,
            "waitForExit": arguments.waitForExit as Any,
            "timeoutSeconds": arguments.timeoutSeconds as Any,
        ].compactMapValues { value in
            if let optional = value as? OptionalProtocol, optional.isNil {
                return nil
            }
            return value
        }

        let inputJSON = try JSONSerialization.data(withJSONObject: requestObject, options: [.sortedKeys])
        do {
            let response = try await execute(arguments: arguments)
            let outputJSON = try JSONSerialization.data(withJSONObject: ["value": response.text], options: [.sortedKeys])
            _ = try? await bridge.recordToolCall(
                name: name,
                inputJSON: inputJSON,
                status: .completed,
                outputJSON: outputJSON,
                errorCode: nil,
                errorText: nil,
                resultSummary: response.summary
            )
            return response.text
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .localShellRuntime,
                fallbackReason: "The local shell runtime may be unavailable, or the command may have failed.",
                error: error
            )
            _ = try? await bridge.recordToolCall(
                name: name,
                inputJSON: inputJSON,
                status: .failed,
                outputJSON: nil,
                errorCode: failure.code,
                errorText: failure.message,
                resultSummary: nil
            )
            return failure.message
        }
    }

    private func execute(arguments: Arguments) async throws -> (text: String, summary: String) {
        let configuration = LocalShellRuntimeExecutionConfiguration(
            storageLocation: bridge.toolConfiguration.localShellRuntimeStorageLocation,
            defaultWorkingDirectory: bridge.toolConfiguration.localShellRuntimeDefaultWorkingDirectory,
            timeoutSeconds: bridge.toolConfiguration.localShellRuntimeTimeoutSeconds,
            maxOutputCharacters: bridge.toolConfiguration.localShellRuntimeMaxOutputCharacters
        )

        let store = await MainActor.run { LocalShellRuntimeStore.shared }
        let normalizedAction = arguments.action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalizedAction {
        case "run_command", "run":
            let command = arguments.command ?? arguments.input ?? ""
            try await authorizeShellCommandIfNeeded(command)
            let result = try await store.runCommand(
                command,
                sessionID: uuid(from: arguments.sessionID),
                waitForExit: arguments.waitForExit ?? true,
                timeoutSeconds: arguments.timeoutSeconds,
                using: configuration
            )
            return (
                encodeCommandResult(result),
                AppLocalization.string("Ran shell command.", default: "Ran shell command.")
            )
        case "create_session":
            let session = try await store.createSession(title: arguments.title, using: configuration)
            let payload = [
                "storageLocation": configuration.storageLocation.rawValue,
                "session": sessionSummaryDictionary(from: session),
            ] as [String: Any]
            return (
                jsonString(from: payload),
                AppLocalization.string("Created shell session.", default: "Created shell session.")
            )
        case "send_input", "send":
            let rawInput = arguments.input ?? arguments.command ?? ""
            let trimmedInput = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedInput.isEmpty == false {
                try await authorizeShellCommandIfNeeded(trimmedInput)
            }
            let input = rawInput
            let session = try await store.sendInput(
                input,
                sessionID: uuid(from: arguments.sessionID),
                using: configuration
            )
            let payload = [
                "storageLocation": configuration.storageLocation.rawValue,
                "session": sessionSummaryDictionary(from: session),
            ] as [String: Any]
            return (
                jsonString(from: payload),
                AppLocalization.string("Sent shell input.", default: "Sent shell input.")
            )
        case "read_terminal", "read", "get_snapshot", "snapshot":
            let result = try await MainActor.run {
                try store.readTerminal(
                    sessionID: uuid(from: arguments.sessionID),
                    cursor: arguments.cursor,
                    maxCharacters: arguments.maxCharacters,
                    using: configuration
                )
            }
            return (
                encodeTerminalReadResult(result),
                AppLocalization.string("Loaded shell terminal output.", default: "Loaded shell terminal output.")
            )
        case "list_sessions":
            let result = try await MainActor.run {
                try store.snapshot(
                    sessionID: uuid(from: arguments.sessionID),
                    commandID: nil,
                    using: configuration
                )
            }
            return (
                encodeSnapshotResult(result),
                AppLocalization.format(
                    "Loaded %lld shell sessions.",
                    default: "Loaded %lld shell sessions.",
                    Int64(result.sessions.count)
                )
            )
        case "interrupt_session", "interrupt":
            let session = try await store.interruptSession(
                sessionID: uuid(from: arguments.sessionID),
                using: configuration
            )
            let payload = [
                "storageLocation": configuration.storageLocation.rawValue,
                "session": sessionSummaryDictionary(from: session),
            ] as [String: Any]
            return (
                jsonString(from: payload),
                AppLocalization.string("Interrupted shell session.", default: "Interrupted shell session.")
            )
        case "terminate_session", "terminate", "terminate_command":
            let session = try await store.terminateSession(
                sessionID: uuid(from: arguments.sessionID),
                using: configuration
            )
            let payload = [
                "storageLocation": configuration.storageLocation.rawValue,
                "session": sessionSummaryDictionary(from: session),
            ] as [String: Any]
            return (
                jsonString(from: payload),
                AppLocalization.string("Stopped shell session.", default: "Stopped shell session.")
            )
        default:
            throw ModelServiceError.httpFailure(0, "Unsupported Local Shell Runtime action: \(arguments.action)")
        }
    }

    private func authorizeShellCommandIfNeeded(_ command: String) async throws {
        let plan = ShellCommandPolicy.makePlan(for: command)
        switch plan.behavior {
        case .allow:
            return
        case .requireApproval:
            try await bridge.authorizeShellCommand(
                command: plan.normalizedCommand,
                summary: plan.summary,
                suggestedPrefixRule: plan.suggestedPrefixRule
            )
        case .deny:
            throw ModelServiceError.httpFailure(
                0,
                plan.denialMessage ?? "This shell command is not allowed."
            )
        }
    }

    private func encodeCommandResult(_ result: LocalShellRuntimeCommandResult) -> String {
        let payload: [String: Any] = [
            "storageLocation": result.storageLocation.rawValue,
            "session": sessionSummaryDictionary(from: result.session),
            "command": commandDictionary(from: result.command),
            "output": result.command.output,
            "exitCode": result.command.exitCode as Any,
            "currentWorkingDirectory": result.session.currentWorkingDirectory,
        ]
        return jsonString(from: payload)
    }

    private func encodeSnapshotResult(_ result: LocalShellRuntimeSnapshotResult) -> String {
        let payload: [String: Any] = [
            "storageLocation": result.storageLocation.rawValue,
            "activeSessionID": result.activeSessionID?.uuidString as Any,
            "session": result.session.map(sessionSummaryDictionary(from:)) as Any,
            "command": result.command.map(commandDictionary(from:)) as Any,
            "sessions": result.sessions.map(sessionSummaryDictionary(from:)),
        ].compactMapValues { value in
            if let optional = value as? OptionalProtocol, optional.isNil {
                return nil
            }
            return value
        }
        return jsonString(from: payload)
    }

    private func encodeTerminalReadResult(_ result: LocalShellRuntimeTerminalReadResult) -> String {
        let payload: [String: Any] = [
            "storageLocation": result.storageLocation.rawValue,
            "cursor": result.cursor,
            "delta": result.delta,
            "transcript": result.transcript,
            "session": sessionSummaryDictionary(from: result.session),
        ]
        return jsonString(from: payload)
    }

    private func commandDictionary(from command: LocalShellRuntimeCommandSnapshot) -> [String: Any] {
        [
            "id": command.id.uuidString,
            "command": command.command,
            "workingDirectory": command.workingDirectory,
            "createdAt": command.createdAt.ISO8601Format(),
            "startedAt": command.startedAt.ISO8601Format(),
            "endedAt": command.endedAt?.ISO8601Format() as Any,
            "status": command.status.rawValue,
            "output": command.output,
            "exitCode": command.exitCode as Any,
            "errorMessage": command.errorMessage as Any,
        ].compactMapValues { value in
            if let optional = value as? OptionalProtocol, optional.isNil {
                return nil
            }
            return value
        }
    }

    private func sessionSummaryDictionary(from session: LocalShellRuntimeSessionSnapshot) -> [String: Any] {
        [
            "id": session.id.uuidString,
            "title": session.title,
            "createdAt": session.createdAt.ISO8601Format(),
            "updatedAt": session.updatedAt.ISO8601Format(),
            "currentWorkingDirectory": session.currentWorkingDirectory,
            "sessionState": session.sessionState.rawValue,
            "shellProcessID": session.shellProcessID as Any,
            "terminalCursor": session.terminalCursorValue,
            "commandCount": session.commands.count
        ].compactMapValues { value in
            if let optional = value as? OptionalProtocol, optional.isNil {
                return nil
            }
            return value
        }
    }

    private func jsonString(from object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    private func uuid(from value: String?) -> UUID? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              trimmed.isEmpty == false else {
            return nil
        }
        return UUID(uuidString: trimmed)
    }
}

private protocol OptionalProtocol {
    nonisolated var isNil: Bool { get }
}

extension Optional: OptionalProtocol {
    nonisolated fileprivate var isNil: Bool { self == nil }
}
#endif
