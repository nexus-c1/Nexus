import Foundation

#if os(macOS)
actor LocalModelServerService {
    static let shared = LocalModelServerService()

    private let session = URLSession.shared
    private let hostURL = URL(string: "http://127.0.0.1:11434")!
    private var serveProcess: Process?

    func verifyAvailability(executableHint: String?, modelIdentifier: String) async throws {
        try await ensureServerRunning(executableHint: executableHint)
        let models = try await listModels()
        let normalizedIdentifier = modelIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard models.contains(where: { $0.lowercased() == normalizedIdentifier.lowercased() }) else {
            throw LocalModelServerError.modelUnavailable(normalizedIdentifier)
        }
    }

    func installModel(
        executableHint: String?,
        modelIdentifier: String,
        modelFilePath: String
    ) async throws {
        try await ensureServerRunning(executableHint: executableHint)
        let executableURL = try resolveExecutableURL(preferred: executableHint)
        let modelfileURL = try makeTemporaryModelfile(
            modelIdentifier: modelIdentifier,
            modelFilePath: modelFilePath
        )
        defer {
            try? FileManager.default.removeItem(at: modelfileURL)
        }

        _ = try await runProcess(
            executableURL: executableURL,
            arguments: [
                "create",
                modelIdentifier,
                "-f",
                modelfileURL.path
            ]
        )
    }

    func uninstallModel(executableHint: String?, modelIdentifier: String) async throws {
        try await ensureServerRunning(executableHint: executableHint)
        let executableURL = try resolveExecutableURL(preferred: executableHint)
        _ = try await runProcess(
            executableURL: executableURL,
            arguments: ["rm", modelIdentifier]
        )
    }

    func streamChat(
        executableHint: String?,
        modelIdentifier: String,
        request: ModelGenerationRequest
    ) async throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        try await ensureServerRunning(executableHint: executableHint)

        let payload: [String: Any] = [
            "model": modelIdentifier,
            "messages": makeMessages(for: request),
            "stream": true,
            "options": [
                "temperature": request.temperature,
                "num_predict": 1200
            ]
        ]

        var urlRequest = URLRequest(url: hostURL.appending(path: "api/chat"))
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: payload)
        urlRequest.timeoutInterval = 60

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await self.session.bytes(for: urlRequest)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw ModelServiceError.invalidHTTPResponse
                    }
                    guard (200..<300).contains(httpResponse.statusCode) else {
                        var preview = ""
                        for try await line in bytes.lines.prefix(6) {
                            preview += line
                        }
                        throw ModelServiceError.httpFailure(httpResponse.statusCode, preview)
                    }

                    var accumulated = ""
                    for try await rawLine in bytes.lines {
                        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard line.isEmpty == false else {
                            continue
                        }

                        guard let data = line.data(using: .utf8) else {
                            continue
                        }

                        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
                        let message = object["message"] as? [String: Any]
                        let delta = message?["content"] as? String ?? ""
                        let done = object["done"] as? Bool ?? false

                        if delta.isEmpty, done {
                            break
                        }
                        guard delta.isEmpty == false else {
                            continue
                        }

                        accumulated += delta
                        continuation.yield(
                            ModelGenerationChunk(
                                textDelta: delta,
                                accumulatedText: accumulated,
                                reasoningDelta: nil,
                                accumulatedReasoning: nil
                            )
                        )
                    }

                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func ensureServerRunning(executableHint: String?) async throws {
        if try await serverIsReachable() {
            return
        }

        if let serveProcess, serveProcess.isRunning {
            try await waitForServerReadiness()
            return
        }

        let executableURL = try resolveExecutableURL(preferred: executableHint)
        let process = Process()
        process.executableURL = executableURL
        process.arguments = ["serve"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()
        serveProcess = process
        try await waitForServerReadiness()
    }

    private func waitForServerReadiness() async throws {
        for _ in 0..<50 {
            if try await serverIsReachable() {
                return
            }
            if let serveProcess, serveProcess.isRunning == false {
                throw LocalModelServerError.serverUnavailable
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw LocalModelServerError.serverUnavailable
    }

    private func serverIsReachable() async throws -> Bool {
        var request = URLRequest(url: hostURL.appending(path: "api/tags"))
        request.httpMethod = "GET"
        request.timeoutInterval = 3
        do {
            let (_, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                return false
            }
            return (200..<300).contains(httpResponse.statusCode)
        } catch {
            return false
        }
    }

    private func listModels() async throws -> [String] {
        var request = URLRequest(url: hostURL.appending(path: "api/tags"))
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ModelServiceError.invalidHTTPResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let preview = String(decoding: data.prefix(240), as: UTF8.self)
            throw ModelServiceError.httpFailure(httpResponse.statusCode, preview)
        }
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let models = object["models"] as? [[String: Any]] ?? []
        return models.compactMap { item in
            (item["name"] as? String) ?? (item["model"] as? String)
        }
    }

    private func resolveExecutableURL(preferred hint: String?) throws -> URL {
        let trimmedHint = (hint ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedHint.isEmpty == false {
            let explicitURL = URL(fileURLWithPath: trimmedHint)
            if FileManager.default.isExecutableFile(atPath: explicitURL.path) {
                return explicitURL
            }
        }

        let candidates = [
            "/usr/local/bin/ollama",
            "/opt/homebrew/bin/ollama",
            "/usr/bin/ollama"
        ]

        if let matchedPath = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return URL(fileURLWithPath: matchedPath)
        }

        throw LocalModelServerError.executableUnavailable
    }

    private func runProcess(executableURL: URL, arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            let stdout = Pipe()
            let stderr = Pipe()

            process.executableURL = executableURL
            process.arguments = arguments
            process.standardOutput = stdout
            process.standardError = stderr

            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
                return
            }

            process.terminationHandler = { process in
                let output = String(decoding: stdout.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                let errorOutput = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                let merged = [output, errorOutput]
                    .filter { $0.isEmpty == false }
                    .joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                if process.terminationStatus == 0 {
                    continuation.resume(returning: merged)
                } else {
                    continuation.resume(
                        throwing: LocalModelServerError.commandFailed(
                            merged.isEmpty
                                ? "ollama \(arguments.joined(separator: " ")) failed with exit code \(process.terminationStatus)."
                                : merged
                        )
                    )
                }
            }
        }
    }

    private func makeTemporaryModelfile(
        modelIdentifier: String,
        modelFilePath: String
    ) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "NexusLocalRuntime", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "\(UUID().uuidString)-Modelfile")
        let contents = "FROM \(modelFilePath)\n"
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func makeMessages(for request: ModelGenerationRequest) -> [[String: String]] {
        var messages = [["role": "system", "content": request.systemPrompt]]
        messages.append(
            contentsOf: request.transcript.map {
                [
                    "role": role(for: $0.role),
                    "content": $0.displayText
                ]
            }
        )

        let normalizedInput = request.normalizedInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalizedInput.isEmpty == false {
            messages.append(["role": "user", "content": normalizedInput])
        }
        return messages
    }

    private func role(for role: TurnRole) -> String {
        switch role {
        case .user:
            "user"
        case .assistant:
            "assistant"
        case .system, .tool:
            "system"
        }
    }
}

enum LocalModelServerError: LocalizedError {
    case executableUnavailable
    case serverUnavailable
    case modelUnavailable(String)
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .executableUnavailable:
            "Ollama is not installed or could not be found. Install Ollama and try again."
        case .serverUnavailable:
            "Ollama could not be started or reached on 127.0.0.1:11434."
        case .modelUnavailable(let identifier):
            "The model \"\(identifier)\" is not installed on the local model server."
        case .commandFailed(let message):
            message
        }
    }
}
#else
actor LocalModelServerService {
    static let shared = LocalModelServerService()

    func verifyAvailability(executableHint: String?, modelIdentifier: String) async throws {
        throw ModelServiceError.unsupportedSource(.localModelServer)
    }

    func installModel(executableHint: String?, modelIdentifier: String, modelFilePath: String) async throws {
        throw ModelServiceError.unsupportedSource(.localModelServer)
    }

    func uninstallModel(executableHint: String?, modelIdentifier: String) async throws {
        throw ModelServiceError.unsupportedSource(.localModelServer)
    }

    func streamChat(
        executableHint: String?,
        modelIdentifier: String,
        request: ModelGenerationRequest
    ) async throws -> AsyncThrowingStream<ModelGenerationChunk, Error> {
        throw ModelServiceError.unsupportedSource(.localModelServer)
    }
}
#endif
