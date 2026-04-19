import Foundation
#if canImport(FoundationModels)
import FoundationModels

enum WebRequestToolError: LocalizedError {
    case invalidMethod
    case unsupportedScheme
    case blockedLocalNetworkAddress(String)
    case requestBodyNotAllowed(String)
    case invalidHTTPResponse
    case httpFailure(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidMethod:
            return "The HTTP method is invalid."
        case .unsupportedScheme:
            return "Only http and https URLs are supported."
        case .blockedLocalNetworkAddress(let host):
            return "Requests to local or private network addresses are not allowed: \(host)."
        case .requestBodyNotAllowed(let method):
            return "\(method) requests must not include a request body."
        case .invalidHTTPResponse:
            return "The server returned a non-HTTP response."
        case .httpFailure(let statusCode, let preview):
            let trimmedPreview = preview.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmedPreview.isEmpty
                ? "The server returned HTTP \(statusCode)."
                : "The server returned HTTP \(statusCode): \(trimmedPreview)"
        }
    }
}

struct WebRequestTool: Tool {
    let name = AgentToolName.webRequest.rawValue
    let description = "Make a simple HTTP request like curl and return the response body."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "HTTP method like GET or POST")
        var method: String

        @Guide(description: "Absolute URL to request")
        var url: String

        @Guide(description: "Optional plain text request body")
        var body: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let requestObject: [String: Any] = [
            "method": arguments.method,
            "url": arguments.url,
            "body": arguments.body ?? NSNull(),
        ]
        let inputJSON = try JSONSerialization.data(withJSONObject: requestObject, options: [.sortedKeys])
        let toolCallID = try? await bridge.startToolCall(name: name, inputJSON: inputJSON)
        do {
            let output = try await performWebRequest(arguments: arguments)
            let outputJSON = try JSONSerialization.data(withJSONObject: ["value": output], options: [.sortedKeys])
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: String(output.prefix(240))
                )
            }
            return output
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .webRequest,
                fallbackReason: "Check the URL or try again later.",
                error: error
            )
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .failed,
                    outputJSON: nil,
                    errorCode: failure.code,
                    errorText: failure.message,
                    resultSummary: nil
                )
            }
            return failure.message
        }
    }

    private func performWebRequest(arguments: Arguments) async throws -> String {
        let normalizedMethod = try Self.normalizedMethod(arguments.method)
        let url = try Self.validatedURL(arguments.url)
        var request = URLRequest(url: url)
        request.httpMethod = normalizedMethod
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        if let body = arguments.body, body.isEmpty == false {
            guard ["GET", "HEAD"].contains(normalizedMethod) == false else {
                throw WebRequestToolError.requestBodyNotAllowed(normalizedMethod)
            }
            request.httpBody = Data(body.utf8)
            request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        request.timeoutInterval = TimeInterval(max(1, bridge.toolConfiguration.webRequestTimeoutSeconds))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw WebRequestToolError.invalidHTTPResponse
        }
        let statusCode = httpResponse.statusCode
        let body = String(decoding: data, as: UTF8.self)
        guard (200..<300).contains(statusCode) else {
            throw WebRequestToolError.httpFailure(statusCode, String(body.prefix(240)))
        }
        let truncated = String(body.prefix(bridge.toolConfiguration.webRequestMaxResponseCharacters))
        return """
        Status: \(statusCode)
        URL: \(url.absoluteString)

        \(truncated)
        """
    }

    private static func normalizedMethod(_ rawValue: String) throws -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let candidate = trimmed.isEmpty ? "GET" : trimmed
        guard candidate.range(of: #"^[A-Z]{1,32}$"#, options: .regularExpression) != nil else {
            throw WebRequestToolError.invalidMethod
        }
        return candidate
    }

    static func validatedURL(_ rawValue: String) throws -> URL {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = url.host(percentEncoded: false),
              host.isEmpty == false else {
            throw WebRequestToolError.unsupportedScheme
        }
        if isBlockedLocalNetworkHost(host) {
            throw WebRequestToolError.blockedLocalNetworkAddress(host)
        }
        return url
    }

    private static func isBlockedLocalNetworkHost(_ host: String) -> Bool {
        let normalized = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
        if normalized == "localhost" || normalized.hasSuffix(".localhost") || normalized.hasSuffix(".local") {
            return true
        }

        if let ipv4 = IPv4Address(normalized) {
            return ipv4.isLoopback || ipv4.isPrivate || ipv4.isLinkLocal || ipv4.isUnspecified
        }
        if let ipv6 = IPv6Address(normalized) {
            return ipv6.isLoopback || ipv6.isUniqueLocal || ipv6.isLinkLocal || ipv6.isUnspecified
        }
        return false
    }
}
#endif

private struct IPv4Address {
    let octets: [UInt8]

    init?(_ value: String) {
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var parsed: [UInt8] = []
        for part in parts {
            guard part.isEmpty == false,
                  part.allSatisfy(\.isNumber),
                  let number = UInt8(part) else {
                return nil
            }
            parsed.append(number)
        }
        octets = parsed
    }

    var isLoopback: Bool { octets[0] == 127 }
    var isPrivate: Bool {
        octets[0] == 10
            || (octets[0] == 172 && (16...31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
    }
    var isLinkLocal: Bool { octets[0] == 169 && octets[1] == 254 }
    var isUnspecified: Bool { octets == [0, 0, 0, 0] }
}

private struct IPv6Address {
    let normalized: String

    init?(_ value: String) {
        let lowercased = value.lowercased()
        guard lowercased.contains(":"),
              lowercased.allSatisfy({ $0.isHexDigit || $0 == ":" || $0 == "." }) else {
            return nil
        }
        normalized = lowercased
    }

    var isLoopback: Bool { normalized == "::1" || normalized == "0:0:0:0:0:0:0:1" }
    var isUniqueLocal: Bool {
        normalized.hasPrefix("fc") || normalized.hasPrefix("fd")
    }
    var isLinkLocal: Bool { normalized.hasPrefix("fe8") || normalized.hasPrefix("fe9") || normalized.hasPrefix("fea") || normalized.hasPrefix("feb") }
    var isUnspecified: Bool { normalized == "::" || normalized == "0:0:0:0:0:0:0:0" }
}
