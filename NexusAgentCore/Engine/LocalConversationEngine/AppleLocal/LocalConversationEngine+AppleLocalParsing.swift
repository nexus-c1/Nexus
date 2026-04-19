import Foundation

extension LocalConversationEngine {
    func parseAppleLocalToolInvocation(from rawResponse: String) throws -> AppleLocalToolInvocation? {
        let trimmed = rawResponse.trimmingCharacters(in: .whitespacesAndNewlines)
        if let dsmlInvocation = try parseAppleLocalDSMLToolInvocation(from: trimmed) {
            return dsmlInvocation
        }
        guard let candidate = extractAppleLocalToolJSONCandidate(from: trimmed) else {
            return nil
        }

        let object = try JSONSerialization.jsonObject(with: Data(candidate.utf8), options: [])
        guard let dictionary = object as? [String: Any] else {
            return nil
        }

        let toolName = (dictionary["tool"] as? String ?? dictionary["name"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard toolName.isEmpty == false else {
            return nil
        }

        let arguments = dictionary["arguments"] as? [String: Any] ?? [:]
        return AppleLocalToolInvocation(name: toolName, arguments: arguments)
    }

    func parseAppleLocalDSMLToolInvocation(from rawResponse: String) throws -> AppleLocalToolInvocation? {
        guard containsRawToolCallMarkup(rawResponse),
              rawResponse.localizedCaseInsensitiveContains("invoke") else {
            return nil
        }

        let invokePattern = #"<\s*(?:[|｜]\s*DSML\s*[|｜]\s*)?invoke\s+name=\"([^\"]+)\"\s*>([\s\S]*?)<\s*/\s*(?:[|｜]\s*DSML\s*[|｜]\s*)?invoke\s*>"#
        guard let invokeRegex = try? NSRegularExpression(pattern: invokePattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(rawResponse.startIndex..<rawResponse.endIndex, in: rawResponse)
        guard let invokeMatch = invokeRegex.firstMatch(in: rawResponse, options: [], range: range),
              let nameRange = Range(invokeMatch.range(at: 1), in: rawResponse),
              let bodyRange = Range(invokeMatch.range(at: 2), in: rawResponse) else {
            return nil
        }

        let toolName = rawResponse[nameRange].trimmingCharacters(in: .whitespacesAndNewlines)
        guard toolName.isEmpty == false else {
            return nil
        }

        let body = String(rawResponse[bodyRange])
        let parameterPattern = #"<\s*(?:[|｜]\s*DSML\s*[|｜]\s*)?parameter\s+name=\"([^\"]+)\"(?:\s+string=\"([^\"]+)\")?\s*>([\s\S]*?)<\s*/\s*(?:[|｜]\s*DSML\s*[|｜]\s*)?parameter\s*>"#
        guard let parameterRegex = try? NSRegularExpression(pattern: parameterPattern, options: [.caseInsensitive]) else {
            return AppleLocalToolInvocation(name: toolName, arguments: [:])
        }
        let bodyRangeNS = NSRange(body.startIndex..<body.endIndex, in: body)
        let matches = parameterRegex.matches(in: body, options: [], range: bodyRangeNS)
        var arguments: [String: Any] = [:]

        for match in matches {
            guard let parameterNameRange = Range(match.range(at: 1), in: body),
                  let parameterValueRange = Range(match.range(at: 3), in: body) else {
                continue
            }

            let parameterName = body[parameterNameRange].trimmingCharacters(in: .whitespacesAndNewlines)
            guard parameterName.isEmpty == false else {
                continue
            }

            let rawValue = body[parameterValueRange].trimmingCharacters(in: .whitespacesAndNewlines)
            let declaredStringFlag: String? = {
                guard match.range(at: 2).location != NSNotFound,
                      let range = Range(match.range(at: 2), in: body) else {
                    return nil
                }
                return String(body[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            }()

            if declaredStringFlag?.caseInsensitiveCompare("true") == .orderedSame {
                arguments[parameterName] = rawValue
            } else if let intValue = Int(rawValue) {
                arguments[parameterName] = intValue
            } else if let doubleValue = Double(rawValue) {
                arguments[parameterName] = doubleValue
            } else if rawValue.caseInsensitiveCompare("true") == .orderedSame {
                arguments[parameterName] = true
            } else if rawValue.caseInsensitiveCompare("false") == .orderedSame {
                arguments[parameterName] = false
            } else {
                arguments[parameterName] = rawValue
            }
        }

        return AppleLocalToolInvocation(name: toolName, arguments: arguments)
    }

    func extractAppleLocalToolJSONCandidate(from rawResponse: String) -> String? {
        if let fencedRange = rawResponse.range(of: "```json"),
           let closingRange = rawResponse.range(of: "```", range: fencedRange.upperBound..<rawResponse.endIndex) {
            return String(rawResponse[fencedRange.upperBound..<closingRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard let start = rawResponse.firstIndex(of: "{"),
              let end = rawResponse.lastIndex(of: "}") else {
            return nil
        }
        return String(rawResponse[start...end])
    }

    func sanitizedAssistantVisibleText(from rawText: String) -> String {
        guard containsRawToolCallMarkup(rawText) else {
            return rawText
        }

        let patterns = [
            #"<\s*[|｜]\s*DSML\s*[|｜]\s*function_calls\s*>[\s\S]*?<\s*/\s*[|｜]\s*DSML\s*[|｜]\s*function_calls\s*>"#,
            #"<\s*function_calls\s*>[\s\S]*?<\s*/\s*function_calls\s*>"#,
            #"<\s*tool_calls\s*>[\s\S]*?<\s*/\s*tool_calls\s*>"#,
            #"<\s*[|｜]\s*DSML\s*[|｜]\s*invoke[\s\S]*?<\s*/\s*[|｜]\s*DSML\s*[|｜]\s*invoke\s*>"#
        ]

        let stripped = patterns.reduce(rawText) { partial, pattern in
            partial.replacingOccurrences(
                of: pattern,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
        }

        let cleanedLines = stripped
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { line in
                line.isEmpty == false && isStandaloneToolMarkupLine(line) == false
            }

        guard cleanedLines.isEmpty == false else {
            return ""
        }
        if cleanedLines.count == 1,
           let onlyLine = cleanedLines.first,
            onlyLine.hasSuffix(":") || onlyLine.hasSuffix("：") {
            return ""
        }
        let visibleText = cleanedLines.joined(separator: "\n")
        if isToolPlanningLeadInOnly(visibleText) {
            return ""
        }

        return visibleText
    }

    func containsRawToolCallMarkup(_ rawText: String) -> Bool {
        let normalized = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.isEmpty == false else {
            return false
        }

        let patterns = [
            #"<\s*[|｜]\s*DSML\s*[|｜]\s*function_calls"#,
            #"<\s*[|｜]\s*DSML\s*[|｜]\s*invoke"#,
            #"<\s*function_calls"#,
            #"<\s*tool_calls"#,
            #"<\s*invoke\s+name="#
        ]
        return patterns.contains { pattern in
            normalized.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    func isStandaloneToolMarkupLine(_ line: String) -> Bool {
        let patterns = [
            #"<\s*[|｜]\s*DSML\s*[|｜][\s\S]*>"#,
            #"<\s*/\s*[|｜]\s*DSML\s*[|｜][\s\S]*>"#,
            #"<\s*function_calls[\s\S]*>"#,
            #"<\s*/\s*function_calls\s*>"#,
            #"<\s*tool_calls[\s\S]*>"#,
            #"<\s*/\s*tool_calls\s*>"#,
            #"<\s*invoke[\s\S]*>"#,
            #"<\s*/\s*invoke\s*>"#
        ]
        return patterns.contains { pattern in
            line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    func isToolPlanningLeadInOnly(_ text: String) -> Bool {
        let normalized = text
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let patterns = [
            #"^\(?[^)]*\)?\s*let me check what tools i can use[^.!?]*[.!?]?$"#,
            #"^\(?[^)]*\)?\s*i(?:'|’)ll check what tools i can use[^.!?]*[.!?]?$"#,
            #"^\(?[^)]*\)?\s*let me use a tool[^.!?]*[.!?]?$"#,
            #"^\(?[^)]*\)?\s*i(?:'|’)ll use a tool[^.!?]*[.!?]?$"#,
            #"^\(?[^)]*\)?\s*checking available tools[^.!?]*[.!?]?$"#,
            #"^.*\blet me (?:check|look|inspect|search|find|open|load|fetch|create|run|use|review|analy[sz]e)\b[^.!?]*[.!?]?$"#,
            #"^.*\bi(?:'|’)ll (?:check|look|inspect|search|find|open|load|fetch|create|run|use|review|analy[sz]e)\b[^.!?]*[.!?]?$"#
        ]
        return patterns.contains { pattern in
            normalized.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }
}
