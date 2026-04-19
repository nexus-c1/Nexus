import Foundation
import SwiftData

extension WatchConversationEngine {
    func streamGenerate(
        using descriptor: WatchModelProviderDescriptor,
        request: WatchModelGenerationRequest
    ) throws -> AsyncThrowingStream<WatchModelGenerationChunk, Error> {
        switch descriptor.source {
        case .foundationModels:
            return try streamWithFoundationModels(using: descriptor, request: request)
        case .localModelServer, .openAICompatibleHTTP:
            return try streamWithCompatibleHTTP(using: descriptor, request: request)
        case .onDeviceModels:
            throw WatchConversationDataError.unsupportedSource(.onDeviceModels)
        }
    }

    func streamWithCompatibleHTTP(
        using descriptor: WatchModelProviderDescriptor,
        request: WatchModelGenerationRequest
    ) throws -> AsyncThrowingStream<WatchModelGenerationChunk, Error> {
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let finalText = try await completeCompatibleHTTPToolConversation(
                        using: descriptor,
                        request: request
                    )
                    continuation.yield(
                        WatchModelGenerationChunk(
                            textDelta: finalText,
                            accumulatedText: finalText
                        )
                    )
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

    func completeCompatibleHTTPToolConversation(
        using descriptor: WatchModelProviderDescriptor,
        request: WatchModelGenerationRequest
    ) async throws -> String {
        let baseURL: String
        switch descriptor.source {
        case .openAICompatibleHTTP:
            baseURL = descriptor.baseURL?.isEmpty == false ? descriptor.baseURL! : "https://api.openai.com/v1/"
        case .localModelServer:
            baseURL = descriptor.baseURL ?? ""
        default:
            baseURL = ""
        }

        guard let endpoint = AgentOpenAIEndpointResolver.chatCompletionsURL(baseURL: baseURL) else {
            throw WatchConversationDataError.invalidBaseURL(baseURL)
        }

        var messages = compatibleAgentMessages(for: request)
        let tools = openAIToolDefinitions(for: request)
        var iteration = 0

        while true {
            try Task.checkCancellation()
            let payload = OpenAIAgentChatRequest(
                model: descriptor.modelIdentifier,
                messages: messages,
                temperature: request.temperature,
                maxTokens: 1200,
                stream: false,
                tools: tools.isEmpty ? nil : tools,
                toolChoice: tools.isEmpty ? nil : "auto"
            )

            var urlRequest = URLRequest(url: endpoint)
            urlRequest.httpMethod = "POST"
            urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let apiKey = descriptor.apiKey, apiKey.isEmpty == false {
                urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            urlRequest.httpBody = try JSONEncoder().encode(payload)

            let (data, response) = try await URLSession.shared.data(for: urlRequest)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw WatchConversationDataError.invalidHTTPResponse
            }
            guard (200..<300).contains(httpResponse.statusCode) else {
                let preview = String(decoding: data.prefix(400), as: UTF8.self)
                throw WatchConversationDataError.httpFailure(httpResponse.statusCode, preview)
            }

            let decoded = try JSONDecoder().decode(OpenAIAgentChatResponse.self, from: data)
            guard let message = decoded.choices.first?.message else {
                throw WatchConversationDataError.emptyResponse
            }

            if let toolCalls = message.toolCalls, toolCalls.isEmpty == false {
                messages.append(
                    OpenAIAgentMessage(
                        role: "assistant",
                        content: message.content ?? "",
                        toolCalls: toolCalls,
                        toolCallID: nil
                    )
                )

                for toolCall in toolCalls {
                    let toolOutput = try await executeOpenAIToolCall(toolCall, request: request)
                    messages.append(
                        OpenAIAgentMessage(
                            role: "tool",
                            content: toolOutput,
                            toolCalls: nil,
                            toolCallID: toolCall.id
                        )
                    )
                }

                iteration += 1
                if iteration >= 8 {
                    throw WatchConversationDataError.httpFailure(0, "Tool call limit reached before final answer.")
                }
                continue
            }

            let finalText = (message.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard finalText.isEmpty == false else {
                throw WatchConversationDataError.emptyResponse
            }
            return finalText
        }
    }

    func compatibleAgentMessages(for request: WatchModelGenerationRequest) -> [OpenAIAgentMessage] {
        var messages = [OpenAIAgentMessage(role: "system", content: request.systemPrompt, toolCalls: nil, toolCallID: nil)]
        messages.append(
            contentsOf: request.additionalSystemMessages.map {
                OpenAIAgentMessage(role: "system", content: $0, toolCalls: nil, toolCallID: nil)
            }
        )
        messages.append(
            contentsOf: request.transcript.map { turn in
                OpenAIAgentMessage(
                    role: compatibleRole(for: turn.role),
                    content: turn.displayText,
                    toolCalls: nil,
                    toolCallID: nil
                )
            }
        )
        let normalizedInput = request.normalizedInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalizedInput.isEmpty == false {
            messages.append(OpenAIAgentMessage(role: "user", content: normalizedInput, toolCalls: nil, toolCallID: nil))
        }
        return messages
    }

    func compatibleRole(for role: WatchTurnRole) -> String {
        switch role {
        case .user:
            "user"
        case .assistant:
            "assistant"
        case .system:
            "system"
        case .tool:
            "tool"
        }
    }

    func openAIToolDefinitions(for request: WatchModelGenerationRequest) -> [OpenAIAgentToolDefinition] {
        let settings = try? ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        let enabledToolNames = Set(settings.map(availableTools(from:)) ?? [])
        return OpenAIToolDefinitionCatalog.makeDefinitions(options: .init(enabledToolNames: enabledToolNames))
    }

    func executeOpenAIToolCall(
        _ toolCall: OpenAIAgentToolCall,
        request: WatchModelGenerationRequest
    ) async throws -> String {
        guard toolCall.type == "function" else {
            throw WatchConversationDataError.httpFailure(0, "Unsupported tool call type: \(toolCall.type)")
        }

        let arguments = try openAIToolArgumentsDictionary(from: toolCall.function.arguments)
        return try await executeToolCall(
            named: toolCall.function.name,
            arguments: arguments,
            request: request
        )
    }

    func executeToolCall(
        named functionName: String,
        arguments: [String: Any],
        request: WatchModelGenerationRequest
    ) async throws -> String {
        guard let toolName = AgentToolName.resolve(functionName) else {
            throw WatchConversationDataError.httpFailure(0, "Unsupported tool call: \(functionName)")
        }
        guard availableTools(from: try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()).contains(toolName) else {
            throw WatchConversationDataError.httpFailure(0, "Tool is disabled on Apple Watch: \(functionName)")
        }

        switch toolName {
        case .currentDateTime:
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.string(from: .now)
        case .deviceStatus:
            return watchDeviceStatusReport()
        case .projectContext:
            return try projectContextReport(conversationID: request.conversationID)
        case .searchConversation:
            let limit = max(arguments["limit"] as? Int ?? 4, 1)
            let query = (arguments["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return try searchConversationReport(
                conversationID: request.conversationID,
                query: query,
                limit: limit
            )
        case .conversationContext:
            let turnCount = max(arguments["turnCount"] as? Int ?? arguments["turn_count"] as? Int ?? 6, 1)
            return try conversationContextReport(
                conversationID: request.conversationID,
                turnCount: turnCount
            )
        case .renameConversationTitle:
            let title = (arguments["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return try renameConversationTitle(title, conversationID: request.conversationID)
        case .webRequest:
            let method = (arguments["method"] as? String ?? "GET").uppercased()
            let url = arguments["url"] as? String ?? ""
            let body = arguments["body"] as? String
            return try await webRequestReport(method: method, url: url, body: body)
        case .currentLocation, .memory, .workspaceBrowser, .workspaceFileLink, .renderMarkdownPDF, .localShellRuntime, .appleReminders, .appleCalendar, .appleWallet, .divingFishMaimai, .listDirectory, .findFiles, .findTextInFiles, .readFile, .createFolder, .createFile, .editFile, .replaceString, .applyPatch:
            throw WatchConversationDataError.httpFailure(0, "Tool is not supported on Apple Watch yet: \(toolName.rawValue)")
        }
    }

    func openAIToolArgumentsDictionary(from rawArguments: String) throws -> [String: Any] {
        let normalized = rawArguments.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.isEmpty {
            return [:]
        }
        let data = Data(normalized.utf8)
        let object = try JSONSerialization.jsonObject(with: data, options: [])
        return object as? [String: Any] ?? [:]
    }

    @MainActor
    func watchDeviceStatusReport() -> String {
        var lines: [String] = []
        let processInfo = ProcessInfo.processInfo
        lines.append("Platform: Apple Watch")
        lines.append("OS Version: \(processInfo.operatingSystemVersionString)")
        lines.append("Low Power Mode: \(processInfo.isLowPowerModeEnabled ? "On" : "Off")")
        lines.append("Thermal State: \(watchThermalStateDescription(processInfo.thermalState))")
        lines.append("Time Zone: \(TimeZone.current.identifier)")
        lines.append("Locale: \(Locale.current.identifier)")
        return lines.joined(separator: "\n")
    }

    func watchThermalStateDescription(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        @unknown default: "Unknown"
        }
    }

    func projectContextReport(conversationID: UUID) throws -> String {
        let conversation = try fetchConversation(id: conversationID)
        guard let project = try fetchProject(id: conversation.projectID) else {
            return "No project is attached to the current conversation."
        }
        return """
        Title: \(project.title)
        Storage: \(project.storageDomain.displayName)
        Folder: \(project.workspaceFolderName)
        Root: \(project.workspaceRootPath)
        Conversation attached to this project: yes
        """
    }

    func conversationContextReport(conversationID: UUID, turnCount: Int) throws -> String {
        let conversation = try fetchConversation(id: conversationID)
        guard let branchID = conversation.primaryBranchID else {
            return "No primary branch is available for this conversation."
        }
        let transcript = try WatchConversationProjectionService(modelContext: modelContext)
            .projectTranscript(conversationID: conversationID, branchID: branchID)
        let lines = transcript.suffix(turnCount).map { "\($0.role.rawValue.capitalized): \($0.displayText)" }
        if lines.isEmpty {
            return "No recent conversation context is available."
        }
        return lines.joined(separator: "\n")
    }

    func searchConversationReport(conversationID: UUID, query: String, limit: Int) throws -> String {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalizedQuery.isEmpty == false else {
            return "The query was empty."
        }
        let conversation = try fetchConversation(id: conversationID)
        guard let branchID = conversation.primaryBranchID else {
            return "No primary branch is available for this conversation."
        }
        let transcript = try WatchConversationProjectionService(modelContext: modelContext)
            .projectTranscript(conversationID: conversationID, branchID: branchID)
        let matches = transcript.compactMap { turn -> String? in
            let text = turn.displayText
            guard text.localizedCaseInsensitiveContains(normalizedQuery) else {
                return nil
            }
            return "\(turn.role.rawValue.capitalized): \(text)"
        }
        let limited = Array(matches.prefix(limit))
        if limited.isEmpty {
            return "No matches found for \"\(normalizedQuery)\"."
        }
        return limited.joined(separator: "\n\n")
    }

    func renameConversationTitle(_ title: String, conversationID: UUID) throws -> String {
        let normalized = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.isEmpty == false else {
            return "The title was empty."
        }
        let conversation = try fetchConversation(id: conversationID)
        conversation.title = String(normalized.prefix(60))
        conversation.updatedAt = .now
        try modelContext.save()
        return "Renamed the conversation to \"\(conversation.title)\"."
    }

    func webRequestReport(method: String, url: String, body: String?) async throws -> String {
        guard let endpoint = URL(string: url), let scheme = endpoint.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
            throw WatchConversationDataError.invalidBaseURL(url)
        }

        let settings = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        var request = URLRequest(url: endpoint)
        request.httpMethod = method
        request.timeoutInterval = TimeInterval(max(settings.webRequestTimeoutSeconds ?? 20, 5))
        if let body, body.isEmpty == false {
            request.httpBody = Data(body.utf8)
            request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw WatchConversationDataError.invalidHTTPResponse
        }

        let text = String(decoding: data, as: UTF8.self)
        let maxLength = max(settings.webRequestMaxResponseCharacters ?? 4000, 200)
        let trimmed = String(text.prefix(maxLength))
        return """
        Status: \(httpResponse.statusCode)

        \(trimmed)
        """
    }
}
