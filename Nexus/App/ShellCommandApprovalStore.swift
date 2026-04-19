import Foundation
import Combine
import SwiftUI
#if os(macOS)
import Network
#endif

struct PendingShellCommandRequest: Identifiable, Equatable {
    let id: UUID
    let command: String
    let summary: String
    let suggestedPrefixRule: String?
    let createdAt: Date

    init(
        id: UUID = UUID(),
        command: String,
        summary: String,
        suggestedPrefixRule: String?,
        createdAt: Date = .now
    ) {
        self.id = id
        self.command = command
        self.summary = summary
        self.suggestedPrefixRule = suggestedPrefixRule
        self.createdAt = createdAt
    }
}

enum ShellCommandApprovalError: LocalizedError {
    case unavailable
    case denied
    case executionFailed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "Shell command execution is unavailable on this platform."
        case .denied:
            return "The user did not approve running the shell command."
        case .executionFailed(let message):
            return message
        }
    }
}

@MainActor
final class ShellCommandApprovalStore: ObservableObject {
    @Published private(set) var pendingRequest: PendingShellCommandRequest?
    @Published private(set) var approvedCommandPrefixes: [String] = []

    private var pendingContinuation: CheckedContinuation<Void, Error>?
    private static let approvedPrefixesDefaultsKey = "ShellCommandApprovalStore.approvedPrefixes"

    init() {
        approvedCommandPrefixes = Self.loadApprovedPrefixes()
    }

    func requestApproval(
        command: String,
        summary: String,
        suggestedPrefixRule: String?
    ) async throws {
#if os(macOS)
        let normalized = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.isEmpty == false else {
            throw ShellCommandApprovalError.executionFailed("The shell command was empty.")
        }
        let normalizedSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        if isApproved(command: normalized) {
            return
        }
        guard pendingRequest == nil, pendingContinuation == nil else {
            throw ShellCommandApprovalError.executionFailed("Another shell command is already waiting for review.")
        }

        let request = PendingShellCommandRequest(
            command: normalized,
            summary: normalizedSummary.isEmpty ? "Shell command" : normalizedSummary,
            suggestedPrefixRule: normalizedPrefix(suggestedPrefixRule)
        )

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                pendingContinuation = continuation
                pendingRequest = request
            }
        } onCancel: {
            Task { @MainActor in
                cancelPendingRequest(id: request.id, error: CancellationError())
            }
        }
#else
        throw ShellCommandApprovalError.unavailable
#endif
    }

    func approvePendingRequest(rememberRule: Bool) {
#if os(macOS)
        guard let request = pendingRequest, let continuation = pendingContinuation else {
            return
        }

        if rememberRule, let suggestedPrefixRule = request.suggestedPrefixRule {
            addApprovedPrefix(suggestedPrefixRule)
        }
        pendingRequest = nil
        pendingContinuation = nil
        continuation.resume()
#endif
    }

    func denyPendingRequest() {
        guard let continuation = pendingContinuation else {
            pendingRequest = nil
            return
        }

        pendingRequest = nil
        pendingContinuation = nil
        continuation.resume(throwing: ShellCommandApprovalError.denied)
    }

    private func cancelPendingRequest(id: UUID, error: Error) {
        guard pendingRequest?.id == id, let continuation = pendingContinuation else {
            return
        }

        pendingRequest = nil
        pendingContinuation = nil
        continuation.resume(throwing: error)
    }

    func isApproved(command: String) -> Bool {
        let normalizedCommand = normalizedPrefix(command)
        return approvedCommandPrefixes.contains { prefix in
            normalizedCommand == prefix || normalizedCommand.hasPrefix(prefix + " ")
        }
    }

    private func addApprovedPrefix(_ prefix: String) {
        let normalized = normalizedPrefix(prefix)
        guard normalized.isEmpty == false else { return }
        if approvedCommandPrefixes.contains(normalized) == false {
            approvedCommandPrefixes.append(normalized)
            approvedCommandPrefixes.sort()
            UserDefaults.standard.set(approvedCommandPrefixes, forKey: Self.approvedPrefixesDefaultsKey)
        }
    }

    private static func loadApprovedPrefixes() -> [String] {
        (UserDefaults.standard.array(forKey: approvedPrefixesDefaultsKey) as? [String] ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { $0.isEmpty == false }
            .sorted()
    }

    private func normalizedPrefix(_ prefix: String?) -> String {
        prefix?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
    }

#if os(macOS)
    private static func run(command: String, userHomeDirectoryPath: String) async throws -> String {
        do {
            return try await runWithCommandHost(
                command: command,
                userHomeDirectoryPath: userHomeDirectoryPath
            )
        } catch ShellCommandHostError.unavailable(let message) {
            throw ShellCommandApprovalError.executionFailed(
                "The external command host is unavailable. Start NexusCommandHost and try again. \(message)"
            )
        }
    }

    private static func runWithCommandHost(command: String, userHomeDirectoryPath: String) async throws -> String {
        let endpoint = NWEndpoint.Host("127.0.0.1")
        let port = NWEndpoint.Port(integerLiteral: 47_831)
        let request = try JSONEncoder().encode(
            ShellCommandHostRequest(command: command, userHomeDirectoryPath: userHomeDirectoryPath)
        ) + Data([0x0A])

        return try await withCheckedThrowingContinuation { continuation in
            let connection = NWConnection(host: endpoint, port: port, using: .tcp)
            let queue = DispatchQueue(label: "com.nexus.shell-command-host-client")
            let lock = NSLock()
            var didResume = false
            let timeoutState = ShellCommandHostTimeoutState()

            func finish(_ result: Result<String, Error>) {
                lock.lock()
                defer { lock.unlock() }
                guard didResume == false else { return }
                didResume = true
                timeoutState.connectionTimeout?.cancel()
                timeoutState.responseTimeout?.cancel()
                connection.cancel()
                continuation.resume(with: result)
            }

            timeoutState.connectionTimeout = DispatchWorkItem {
                finish(.failure(ShellCommandHostError.unavailable("Timed out waiting for the external shell host.")))
            }

            func receiveResponse(accumulated: Data = Data()) {
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, isComplete, error in
                    if let error {
                        finish(.failure(ShellCommandHostError.unavailable(error.localizedDescription)))
                        return
                    }

                    var combined = accumulated
                    if let data {
                        combined.append(data)
                    }

                    if let newlineIndex = combined.firstIndex(of: 0x0A) {
                        do {
                            let object = try JSONSerialization.jsonObject(
                                with: Data(combined[..<newlineIndex]),
                                options: []
                            ) as? [String: Any] ?? [:]
                            let success = object["success"] as? Bool ?? false
                            if success {
                                let output = (object["output"] as? String)?
                                    .trimmingCharacters(in: .whitespacesAndNewlines)
                                finish(.success(output?.isEmpty == false ? output! : "Command completed with no output."))
                            } else {
                                let message = object["error"] as? String ?? "The shell command host reported an unknown failure."
                                finish(.failure(ShellCommandApprovalError.executionFailed(message)))
                            }
                        } catch {
                            finish(.failure(ShellCommandHostError.unavailable(error.localizedDescription)))
                        }
                        return
                    }

                    if isComplete {
                        finish(.failure(ShellCommandHostError.unavailable("The shell command host closed the connection before responding.")))
                        return
                    }

                    receiveResponse(accumulated: combined)
                }
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    timeoutState.connectionTimeout?.cancel()
                    connection.send(content: request, completion: .contentProcessed { error in
                        if let error {
                            finish(.failure(ShellCommandHostError.unavailable(error.localizedDescription)))
                            return
                        }
                        let timeout = DispatchWorkItem {
                            finish(.failure(ShellCommandHostError.unavailable("Timed out waiting for the external shell host response.")))
                        }
                        timeoutState.responseTimeout = timeout
                        queue.asyncAfter(deadline: .now() + 300, execute: timeout)
                        receiveResponse()
                    })
                case .failed(let error):
                    finish(.failure(ShellCommandHostError.unavailable(error.localizedDescription)))
                case .waiting(let error):
                    finish(.failure(ShellCommandHostError.unavailable(error.localizedDescription)))
                default:
                    break
                }
            }

            connection.start(queue: queue)

            if let connectionTimeout = timeoutState.connectionTimeout {
                queue.asyncAfter(deadline: .now() + 1.5, execute: connectionTimeout)
            }
        }
    }

#endif
}
#if os(macOS)
private struct ShellCommandHostRequest: Codable, Sendable {
    let command: String
    let userHomeDirectoryPath: String
}

private final class ShellCommandHostTimeoutState: @unchecked Sendable {
    nonisolated(unsafe) var connectionTimeout: DispatchWorkItem?
    nonisolated(unsafe) var responseTimeout: DispatchWorkItem?
}

private enum ShellCommandHostError: Error, Sendable {
    case unavailable(String)
}
#endif
