import Foundation

enum ShellCommandAuthorizationBehavior: Sendable {
    case allow
    case requireApproval
    case deny
}

struct ShellCommandAuthorizationPlan: Sendable {
    let normalizedCommand: String
    let summary: String
    let suggestedPrefixRule: String?
    let behavior: ShellCommandAuthorizationBehavior
    let denialMessage: String?
}

enum ShellCommandPolicy {
    nonisolated private static let readOnlyCommands: Set<String> = [
        "cat", "du", "env", "fd", "file", "find", "git", "grep", "head", "id", "less", "ls",
        "more", "pwd", "rg", "stat", "tail", "tree", "uname", "wc", "whereis", "which", "whoami"
    ]

    nonisolated private static let networkCommands: Set<String> = [
        "curl", "dig", "host", "nc", "ncat", "nmap", "nslookup", "ping", "scp", "sftp", "ssh",
        "telnet", "traceroute", "wget"
    ]

    nonisolated private static let writeCommands: Set<String> = [
        "chmod", "chown", "cp", "git", "install", "ln", "mkdir", "mktemp", "mv", "npm", "pnpm",
        "python", "python3", "rm", "ruby", "sed", "swift", "tee", "touch", "uv", "xcodebuild", "yarn"
    ]

    nonisolated private static let shellWrapperCommands: Set<String> = [
        "bash", "env", "fish", "node", "osascript", "perl", "python", "python3", "ruby", "sh", "xargs", "zsh"
    ]

    nonisolated private static let deniedFragments: [String] = [
        "sudo ",
        " doas ",
        " pkexec ",
        "rm -rf /",
        "mkfs",
        "diskutil erase",
        "shutdown",
        "reboot",
        "launchctl bootout",
        ":(){:|:&};:"
    ]

    nonisolated static func makePlan(for rawCommand: String) -> ShellCommandAuthorizationPlan {
        let normalizedCommand = rawCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = " " + normalizedCommand.lowercased() + " "

        if normalizedCommand.isEmpty {
            return ShellCommandAuthorizationPlan(
                normalizedCommand: normalizedCommand,
                summary: "Empty shell command",
                suggestedPrefixRule: nil,
                behavior: .deny,
                denialMessage: "The shell command was empty."
            )
        }

        if deniedFragments.contains(where: { lowered.contains($0) }) {
            return ShellCommandAuthorizationPlan(
                normalizedCommand: normalizedCommand,
                summary: "Blocked dangerous shell command",
                suggestedPrefixRule: nil,
                behavior: .deny,
                denialMessage: "This shell command is blocked because it includes dangerous or elevated operations."
            )
        }

        let commandName = baseCommand(in: normalizedCommand)
        let hasSubstitution = normalizedCommand.contains("$(") || normalizedCommand.contains("`")
        let hasWriteRedirection = normalizedCommand.contains(">") || normalizedCommand.contains(">>")
        let hasShellOperators = normalizedCommand.contains(";") || normalizedCommand.contains("&&") || normalizedCommand.contains("||")
        let suggestedPrefixRule = suggestedPrefix(for: normalizedCommand)

        if networkCommands.contains(commandName) {
            return ShellCommandAuthorizationPlan(
                normalizedCommand: normalizedCommand,
                summary: "Network shell command",
                suggestedPrefixRule: suggestedPrefixRule,
                behavior: .requireApproval,
                denialMessage: nil
            )
        }

        if shellWrapperCommands.contains(commandName) || hasSubstitution {
            return ShellCommandAuthorizationPlan(
                normalizedCommand: normalizedCommand,
                summary: "Programmable shell command",
                suggestedPrefixRule: suggestedPrefixRule,
                behavior: .requireApproval,
                denialMessage: nil
            )
        }

        if commandName == "git" {
            let subcommand = gitSubcommand(in: normalizedCommand)
            if ["status", "diff", "show", "log", "branch", "rev-parse"].contains(subcommand) {
                return ShellCommandAuthorizationPlan(
                    normalizedCommand: normalizedCommand,
                    summary: "Read-only git command",
                    suggestedPrefixRule: suggestedPrefixRule,
                    behavior: .allow,
                    denialMessage: nil
                )
            }
            return ShellCommandAuthorizationPlan(
                normalizedCommand: normalizedCommand,
                summary: "Git write command",
                suggestedPrefixRule: suggestedPrefixRule,
                behavior: .requireApproval,
                denialMessage: nil
            )
        }

        if readOnlyCommands.contains(commandName), hasWriteRedirection == false, hasShellOperators == false {
            return ShellCommandAuthorizationPlan(
                normalizedCommand: normalizedCommand,
                summary: "Read-only shell command",
                suggestedPrefixRule: suggestedPrefixRule,
                behavior: .allow,
                denialMessage: nil
            )
        }

        if writeCommands.contains(commandName) || hasWriteRedirection || hasShellOperators {
            return ShellCommandAuthorizationPlan(
                normalizedCommand: normalizedCommand,
                summary: "Shell command that may modify files or project state",
                suggestedPrefixRule: suggestedPrefixRule,
                behavior: .requireApproval,
                denialMessage: nil
            )
        }

        return ShellCommandAuthorizationPlan(
            normalizedCommand: normalizedCommand,
            summary: "Unclassified shell command",
            suggestedPrefixRule: suggestedPrefixRule,
            behavior: .requireApproval,
            denialMessage: nil
        )
    }

    nonisolated private static func baseCommand(in command: String) -> String {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return "" }
        let tokens = trimmed.split(whereSeparator: \.isWhitespace)
        var index = 0
        while index < tokens.count, tokens[index].contains("="), tokens[index].contains("/") == false {
            index += 1
        }
        guard index < tokens.count else { return "" }
        return String(tokens[index]).lowercased()
    }

    nonisolated private static func gitSubcommand(in command: String) -> String {
        let tokens = command.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let gitIndex = tokens.firstIndex(where: { $0.lowercased() == "git" }),
              gitIndex + 1 < tokens.count else {
            return ""
        }
        return tokens[gitIndex + 1].lowercased()
    }

    nonisolated private static func suggestedPrefix(for command: String) -> String? {
        let tokens = command.split(whereSeparator: \.isWhitespace).map(String.init)
        guard tokens.isEmpty == false else { return nil }
        if tokens.count >= 2, tokens[0].allSatisfy({ !$0.isWhitespace }) {
            let second = tokens[1]
            if second.hasPrefix("-") == false, second.contains("/") == false, Int(second) == nil {
                return "\(tokens[0]) \(second)"
            }
        }
        return tokens.first
    }
}
