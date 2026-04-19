import Foundation
import Network

private let listenerPort = NWEndpoint.Port(integerLiteral: 47_831)

private struct HostRequest: Codable {
    let command: String
    let userHomeDirectoryPath: String?
}

private struct HostResponse: Codable {
    let success: Bool
    let output: String?
    let error: String?
}

private final class CommandHost {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "com.nexus.command-host")
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init() throws {
        listener = try NWListener(using: .tcp, on: listenerPort)
        listener.service = nil
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
    }

    func run() {
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                fputs("NexusCommandHost listening on 127.0.0.1:\(listenerPort.rawValue)\n", stderr)
            case .failed(let error):
                fputs("NexusCommandHost listener failed: \(error.localizedDescription)\n", stderr)
                exit(1)
            default:
                break
            }
        }

        listener.start(queue: queue)
        dispatchMain()
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequest(on: connection, accumulated: Data())
    }

    private func receiveRequest(on connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }

            if let error {
                self.respond(
                    HostResponse(success: false, output: nil, error: error.localizedDescription),
                    on: connection
                )
                return
            }

            var combined = accumulated
            if let data {
                combined.append(data)
            }

            if let newlineIndex = combined.firstIndex(of: 0x0A) {
                let payload = combined[..<newlineIndex]
                self.process(payload: Data(payload), on: connection)
                return
            }

            if isComplete {
                self.process(payload: combined, on: connection)
                return
            }

            self.receiveRequest(on: connection, accumulated: combined)
        }
    }

    private func process(payload: Data, on connection: NWConnection) {
        guard payload.isEmpty == false else {
            respond(HostResponse(success: false, output: nil, error: "The request payload was empty."), on: connection)
            return
        }

        do {
            let request = try decoder.decode(HostRequest.self, from: payload)
            let output = try run(
                command: request.command,
                userHomeDirectoryPath: request.userHomeDirectoryPath
            )
            respond(HostResponse(success: true, output: output, error: nil), on: connection)
        } catch {
            respond(HostResponse(success: false, output: nil, error: error.localizedDescription), on: connection)
        }
    }

    private func respond(_ response: HostResponse, on connection: NWConnection) {
        let payload: Data
        do {
            payload = try encoder.encode(response) + Data([0x0A])
        } catch {
            connection.cancel()
            return
        }

        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func run(command: String, userHomeDirectoryPath: String?) throws -> String {
        let process = Process()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        let homeDirectoryURL = resolvedHomeDirectoryURL(from: userHomeDirectoryPath)

        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", command]
        process.environment = shellEnvironment(homeDirectoryURL: homeDirectoryURL)
        process.currentDirectoryURL = homeDirectoryURL
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let outputCollector = ProcessOutputCollector(
            stdoutHandle: stdoutPipe.fileHandleForReading,
            stderrHandle: stderrPipe.fileHandleForReading
        )
        try process.run()
        outputCollector.start()
        process.waitUntilExit()
        let (stdout, stderr) = outputCollector.finish()

        let output = [stdout, stderr]
            .filter { $0.isEmpty == false }
            .joined(separator: stdout.isEmpty || stderr.isEmpty ? "" : "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if process.terminationStatus == 0 {
            let normalizedOutput = output.isEmpty ? "Command completed with no output." : output
            return String(normalizedOutput.prefix(8_000))
        }

        let message: String
        if process.terminationStatus == 127 {
            let path = shellEnvironment()["PATH"] ?? ""
            message = output.isEmpty
                ? "The shell command could not be found. PATH=\(path)"
                : "The shell command could not be found.\n\(output)\nPATH=\(path)"
        } else {
            message = output.isEmpty
                ? "The shell command failed with exit code \(process.terminationStatus)."
                : "The shell command failed with exit code \(process.terminationStatus).\n\(output)"
        }
        throw NSError(
            domain: "NexusCommandHost",
            code: Int(process.terminationStatus),
            userInfo: [NSLocalizedDescriptionKey: String(message.prefix(8_000))]
        )
    }

    private func resolvedHomeDirectoryURL(from requestedPath: String?) -> URL {
        let fallback = FileManager.default.homeDirectoryForCurrentUser
        guard let trimmedPath = requestedPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              trimmedPath.isEmpty == false else {
            return fallback
        }

        let candidate = URL(fileURLWithPath: trimmedPath, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return fallback
        }
        return candidate
    }

    private func shellEnvironment(homeDirectoryURL: URL) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let preferredComponents = [
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "/usr/local/sbin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
            "/Library/Apple/usr/bin",
        ]
        let existingComponents = (environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
        let mergedPath = preferredComponents + existingComponents.filter { preferredComponents.contains($0) == false }
        environment["PATH"] = mergedPath.joined(separator: ":")
        environment["HOME"] = homeDirectoryURL.path
        return environment
    }
}

private final class ProcessOutputCollector {
    private let stdoutHandle: FileHandle
    private let stderrHandle: FileHandle
    private let lock = NSLock()
    private let group = DispatchGroup()
    private var stdoutData = Data()
    private var stderrData = Data()

    init(stdoutHandle: FileHandle, stderrHandle: FileHandle) {
        self.stdoutHandle = stdoutHandle
        self.stderrHandle = stderrHandle
    }

    func start() {
        startReading(from: stdoutHandle, assignToStdout: true)
        startReading(from: stderrHandle, assignToStdout: false)
    }

    func finish() -> (stdout: String, stderr: String) {
        group.wait()
        return (
            String(decoding: stdoutData, as: UTF8.self),
            String(decoding: stderrData, as: UTF8.self)
        )
    }

    private func startReading(from handle: FileHandle, assignToStdout: Bool) {
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            defer { self?.group.leave() }
            let data = handle.readDataToEndOfFile()
            guard let self else { return }
            lock.lock()
            if assignToStdout {
                stdoutData = data
            } else {
                stderrData = data
            }
            lock.unlock()
        }
    }
}

do {
    try CommandHost().run()
} catch {
    fputs("NexusCommandHost failed to start: \(error.localizedDescription)\n", stderr)
    exit(1)
}
