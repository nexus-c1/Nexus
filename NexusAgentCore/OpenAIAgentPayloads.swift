import Foundation

public enum AgentOpenAIEndpointResolver {
    public static func chatCompletionsURL(baseURL: String) -> URL? {
        let normalized = baseURL.hasSuffix("/") ? String(baseURL.dropLast()) : baseURL
        guard let url = URL(string: normalized) else {
            return nil
        }

        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if path.hasSuffix("chat/completions") {
            return url
        }
        if path.hasSuffix("v1") {
            return url.appending(path: "chat/completions")
        }
        return url.appending(path: "chat/completions")
    }
}

public struct OpenAIAgentChatRequest: Encodable {
    public let model: String
    public let messages: [OpenAIAgentMessage]
    public let temperature: Double
    public let maxTokens: Int
    public let stream: Bool
    public let tools: [OpenAIAgentToolDefinition]?
    public let toolChoice: String?

    public init(
        model: String,
        messages: [OpenAIAgentMessage],
        temperature: Double,
        maxTokens: Int,
        stream: Bool,
        tools: [OpenAIAgentToolDefinition]?,
        toolChoice: String?
    ) {
        self.model = model
        self.messages = messages
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.stream = stream
        self.tools = tools
        self.toolChoice = toolChoice
    }

    private enum CodingKeys: String, CodingKey {
        case model
        case messages
        case temperature
        case maxTokens = "max_tokens"
        case stream
        case tools
        case toolChoice = "tool_choice"
    }
}

public struct OpenAIAgentStreamResponse: Decodable {
    public let choices: [OpenAIAgentStreamChoice]
}

public struct OpenAIAgentStreamChoice: Decodable {
    public let delta: OpenAIAgentStreamDelta?
}

public struct OpenAIAgentStreamDelta: Decodable {
    public let content: String?
    public let reasoningContent: String?

    private enum CodingKeys: String, CodingKey {
        case content
        case reasoningContent = "reasoning_content"
    }
}

public struct OpenAIAgentMessage: Encodable {
    public let role: String
    public let content: String
    public let imageParts: [OpenAIAgentImagePart]?
    public let toolCalls: [OpenAIAgentToolCall]?
    public let toolCallID: String?

    public init(role: String, content: String, toolCalls: [OpenAIAgentToolCall]?, toolCallID: String?) {
        self.role = role
        self.content = content
        self.imageParts = nil
        self.toolCalls = toolCalls
        self.toolCallID = toolCallID
    }

    public init(role: String, content: String, imageParts: [OpenAIAgentImagePart], toolCalls: [OpenAIAgentToolCall]?, toolCallID: String?) {
        self.role = role
        self.content = content
        self.imageParts = imageParts.isEmpty ? nil : imageParts
        self.toolCalls = toolCalls
        self.toolCallID = toolCallID
    }

    private enum CodingKeys: String, CodingKey {
        case role
        case content
        case toolCalls = "tool_calls"
        case toolCallID = "tool_call_id"
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(role, forKey: .role)
        if let imageParts, !imageParts.isEmpty {
            var parts: [OpenAIAgentContentPart] = [.text(content)]
            parts.append(contentsOf: imageParts.map { .imageURL($0.dataURL) })
            try container.encode(parts, forKey: .content)
        } else {
            try container.encode(content, forKey: .content)
        }
        try container.encodeIfPresent(toolCalls, forKey: .toolCalls)
        try container.encodeIfPresent(toolCallID, forKey: .toolCallID)
    }
}

public struct OpenAIAgentImagePart: Sendable {
    public let mimeType: String
    public let base64Data: String

    nonisolated public init(mimeType: String, base64Data: String) {
        self.mimeType = mimeType
        self.base64Data = base64Data
    }

    nonisolated public var dataURL: String {
        "data:\(mimeType);base64,\(base64Data)"
    }
}

public enum OpenAIAgentContentPart: Encodable {
    case text(String)
    case imageURL(String)

    private enum CodingKeys: String, CodingKey {
        case type
        case text
        case imageURL = "image_url"
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let string):
            try container.encode("text", forKey: .type)
            try container.encode(string, forKey: .text)
        case .imageURL(let url):
            try container.encode("image_url", forKey: .type)
            try container.encode(["url": url], forKey: .imageURL)
        }
    }
}

public struct OpenAIAgentChatResponse: Decodable {
    public let choices: [OpenAIAgentChoice]
}

public struct OpenAIAgentChoice: Decodable {
    public let message: OpenAIAgentResponseMessage
}

public struct OpenAIAgentResponseMessage: Decodable {
    public let content: String?
    public let reasoningContent: String?
    public let toolCalls: [OpenAIAgentToolCall]?

    private enum CodingKeys: String, CodingKey {
        case content
        case reasoningContent = "reasoning_content"
        case toolCalls = "tool_calls"
    }
}

public struct OpenAIAgentToolCall: Codable {
    public let id: String
    public let type: String
    public let function: OpenAIAgentToolFunctionCall
}

public struct OpenAIAgentToolFunctionCall: Codable {
    public let name: String
    public let arguments: String
}

public struct OpenAIAgentToolDefinition: Encodable {
    public let type: String
    public let function: OpenAIAgentFunctionDefinition

    public init(type: String, function: OpenAIAgentFunctionDefinition) {
        self.type = type
        self.function = function
    }
}

public struct OpenAIAgentFunctionDefinition: Encodable {
    public let name: String
    public let description: String
    public let parameters: OpenAIAgentJSONSchema

    public init(name: String, description: String, parameters: OpenAIAgentJSONSchema) {
        self.name = name
        self.description = description
        self.parameters = parameters
    }
}

public struct OpenAIAgentJSONSchema: Encodable {
    public let type: String
    public let properties: [String: OpenAIAgentJSONProperty]
    public let required: [String]

    public static func object(
        properties: [String: OpenAIAgentJSONProperty],
        required: [String]
    ) -> OpenAIAgentJSONSchema {
        OpenAIAgentJSONSchema(type: "object", properties: properties, required: required)
    }
}

public struct OpenAIAgentJSONProperty: Encodable {
    public let type: String
    public let description: String

    public static func string(description: String) -> OpenAIAgentJSONProperty {
        OpenAIAgentJSONProperty(type: "string", description: description)
    }

    public static func integer(description: String) -> OpenAIAgentJSONProperty {
        OpenAIAgentJSONProperty(type: "integer", description: description)
    }

    public static func boolean(description: String) -> OpenAIAgentJSONProperty {
        OpenAIAgentJSONProperty(type: "boolean", description: description)
    }
}
