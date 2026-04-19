import Foundation
import OSLog
import SwiftData
import Darwin
#if canImport(AVFAudio)
import AVFAudio
#endif
#if canImport(UIKit)
import UIKit
#endif
#if canImport(FoundationModels)
import FoundationModels
#endif

struct AgentRoutingContext: Sendable {
    let conversationID: UUID
    let branchID: UUID
    let userInput: String
    let transcript: [ProjectedTurn]
}

struct AgentRoute: Sendable {
    let normalizedInput: String
    let requiresTools: Bool
    let shouldCheckpoint: Bool
}

struct AgentPlan: Sendable {
    let systemPrompt: String
    let requestedTools: [String]
}

struct ToolExecutionResult: Sendable {
    let toolName: String
    let summary: String
}

protocol AgentRouter {
    func route(_ context: AgentRoutingContext) async throws -> AgentRoute
}

protocol AgentPlanner {
    func plan(for route: AgentRoute, transcript: [ProjectedTurn]) async throws -> AgentPlan
}

protocol ToolExecutor {
    func execute(plan: AgentPlan) async throws -> [ToolExecutionResult]
}

protocol CheckpointSummarizer {
    func summarizeIfNeeded(
        conversationID: UUID,
        branchID: UUID,
        transcript: [ProjectedTurn]
    ) async throws -> String?
}

struct SubmissionResult: Sendable {
    let userTurnID: UUID
    let assistantTurnID: UUID
    let summary: String?
}

struct LocalAgentRouter: AgentRouter {
    func route(_ context: AgentRoutingContext) async throws -> AgentRoute {
        let normalized = context.userInput
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")

        return AgentRoute(
            normalizedInput: normalized,
            requiresTools: false,
            shouldCheckpoint: context.transcript.count >= 8
        )
    }
}

struct LocalAgentPlanner: AgentPlanner {
    let modelContext: ModelContext

    static let defaultSystemPrompt = """
        You are Aura, a concise and helpful AI assistant inside a chat app named Nexus.
        Use the transcript as the source of truth, answer directly, and keep responses compact unless the user asks for depth.
        """

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func plan(for route: AgentRoute, transcript: [ProjectedTurn]) async throws -> AgentPlan {
        let settings = try ModelServiceSettingsRepository(modelContext: modelContext).loadOrCreateSettings()
        let overridePrompt = (settings.customSystemPrompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let basePrompt = overridePrompt.isEmpty ? Self.defaultSystemPrompt : overridePrompt
        return AgentPlan(
            systemPrompt: personalizedSystemPrompt(basePrompt: basePrompt, settings: settings)
                + responseFormattingPolicyPrompt()
                + availableSkillsPrompt(using: settings),
            requestedTools: []
        )
    }

    private func responseFormattingPolicyPrompt() -> String {
        """

        Response formatting policy:
        - Never output raw tool-call markup, XML, DSML, pseudo-function syntax, or tool manifests in visible assistant text.
        - Never describe a tool call before making it. Either call the tool through the runtime interface or answer normally.
        - Do not emit placeholder narration such as “let me check tools” or similar lead-in text when the next action is a tool call.
        - After tool use is complete, return only the final user-facing answer.
        """
    }

    private func personalizedSystemPrompt(basePrompt: String, settings: ModelServiceSettings) -> String {
        let assistantName = (settings.preferredAssistantName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let userName = (settings.preferredUserName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        guard assistantName.isEmpty == false || userName.isEmpty == false else {
            return basePrompt
        }

        var lines: [String] = []
        lines.append("Personalization:")
        if assistantName.isEmpty == false {
            lines.append("- The assistant should be called \(assistantName).")
        }
        if userName.isEmpty == false {
            lines.append("- The user should be called \(userName).")
        }
        lines.append("- Use these names naturally when relevant.")

        return lines.joined(separator: "\n") + "\n\n" + basePrompt
    }

    private func availableSkillsPrompt(using settings: ModelServiceSettings) -> String {
        guard settings.skillsEnabled ?? true else {
            return ""
        }

        let descriptor = FetchDescriptor<WorkshopSkillPackage>()
        let packages = (try? modelContext.fetch(descriptor)) ?? []
        let enabledPackages = packages
            .filter(\.enabled)
            .sorted {
                let left = $0.nickname.isEmpty ? $0.name : $0.nickname
                let right = $1.nickname.isEmpty ? $1.name : $1.nickname
                return left.localizedCaseInsensitiveCompare(right) == .orderedAscending
            }

        guard enabledPackages.isEmpty == false else {
            return ""
        }

        let skillLines = enabledPackages.map { package in
            let displayName = package.nickname.isEmpty ? package.name : package.nickname
            let summary = package.summaryText.trimmingCharacters(in: .whitespacesAndNewlines)
            return summary.isEmpty ? "- \(displayName) [\(package.name)]" : "- \(displayName) [\(package.name)]: \(summary)"
        }.joined(separator: "\n")

        return """

        Available skills:
        \(skillLines)

        Skills are separate from tools. If one is relevant, call `read_skill` with the full visible skill label (for example `User Location [CurrentUserLocation]`) or the identifier inside brackets, read it fully, and then follow it.
        Do not claim to use a skill unless you have loaded it with `read_skill`.
        """
    }
}

func normalizedSkillLookupKey(_ value: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.isEmpty == false else {
        return ""
    }

    let separatedCamelCase = trimmed
        .replacingOccurrences(
            of: "([a-z0-9])([A-Z])",
            with: "$1 $2",
            options: .regularExpression
        )
        .replacingOccurrences(
            of: "([A-Z])([A-Z][a-z])",
            with: "$1 $2",
            options: .regularExpression
        )
        .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
        .lowercased()

    let sanitizedScalars = separatedCamelCase.unicodeScalars.map { scalar -> Character in
        CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
    }

    return String(sanitizedScalars)
        .split(whereSeparator: \.isWhitespace)
        .joined(separator: " ")
}

func markdownTitle(for skillText: String) -> String? {
    for line in skillText.split(whereSeparator: \.isNewline) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("# ") {
            return String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
    return nil
}

func skillAliases(for package: WorkshopSkillPackage) -> [String] {
    let displayName = package.nickname.isEmpty ? package.name : package.nickname
    var aliases = [
        package.name,
        displayName,
        "\(displayName) [\(package.name)]"
    ]

    if package.nickname.isEmpty == false {
        aliases.append(package.nickname)
    }

    if let title = markdownTitle(for: package.skillText), title.isEmpty == false {
        aliases.append(title)
    }

    var seen = Set<String>()
    return aliases.filter { alias in
        let key = normalizedSkillLookupKey(alias)
        guard key.isEmpty == false, seen.contains(key) == false else {
            return false
        }
        seen.insert(key)
        return true
    }
}

func requestedSkillLookupKeys(_ requestedName: String) -> Set<String> {
    var candidates = [requestedName]
    let trimmed = requestedName.trimmingCharacters(in: .whitespacesAndNewlines)

    if let openBracket = trimmed.firstIndex(of: "["),
       let closeBracket = trimmed[openBracket...].firstIndex(of: "]"),
       openBracket < closeBracket {
        let displayPart = trimmed[..<openBracket].trimmingCharacters(in: .whitespacesAndNewlines)
        let identifierPart = trimmed[trimmed.index(after: openBracket)..<closeBracket]
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if displayPart.isEmpty == false {
            candidates.append(String(displayPart))
        }
        if identifierPart.isEmpty == false {
            candidates.append(String(identifierPart))
        }
    }

    return Set(
        candidates
            .map(normalizedSkillLookupKey)
            .filter { $0.isEmpty == false }
    )
}

func resolvedSkillPackage(
    named requestedName: String,
    from packages: [WorkshopSkillPackage]
) -> WorkshopSkillPackage? {
    let lookupKeys = requestedSkillLookupKeys(requestedName)
    guard lookupKeys.isEmpty == false else {
        return nil
    }

    return packages.first { package in
        package.enabled && skillAliases(for: package).contains {
            lookupKeys.contains(normalizedSkillLookupKey($0))
        }
    }
}

func availableSkillNames(from packages: [WorkshopSkillPackage]) -> String {
    packages
        .filter(\.enabled)
        .map { package in
            let displayName = package.nickname.isEmpty ? package.name : package.nickname
            return "\(displayName) [\(package.name)]"
        }
        .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        .joined(separator: ", ")
}

struct NoOpToolExecutor: ToolExecutor {
    func execute(plan: AgentPlan) async throws -> [ToolExecutionResult] {
        plan.requestedTools.map { ToolExecutionResult(toolName: $0, summary: "No-op") }
    }
}

struct NoOpCheckpointSummarizer: CheckpointSummarizer {
    func summarizeIfNeeded(
        conversationID: UUID,
        branchID: UUID,
        transcript: [ProjectedTurn]
    ) async throws -> String? {
        nil
    }
}
