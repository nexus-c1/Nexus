import Foundation

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case english = "en"
    case spanish = "es"
    case french = "fr"
    case chineseSimplified = "zh-Hans"
    case chineseTraditional = "zh-Hant"
    case japanese = "ja"

    nonisolated static let storageKey = "selectedAppLanguage"

    var id: String { rawValue }

    nonisolated var locale: Locale {
        switch self {
        case .system:
            .autoupdatingCurrent
        case .english:
            Locale(identifier: "en")
        case .spanish:
            Locale(identifier: "es")
        case .french:
            Locale(identifier: "fr")
        case .chineseSimplified:
            Locale(identifier: "zh-Hans")
        case .chineseTraditional:
            Locale(identifier: "zh-Hant")
        case .japanese:
            Locale(identifier: "ja")
        }
    }

    nonisolated var bundleLocalizationCode: String? {
        switch self {
        case .system:
            nil
        case .english:
            "en"
        case .spanish:
            "es"
        case .french:
            "fr"
        case .chineseSimplified:
            "zh-Hans"
        case .chineseTraditional:
            "zh-Hant"
        case .japanese:
            "ja"
        }
    }

    nonisolated var pickerDisplayName: String {
        switch self {
        case .system:
            AppLocalization.string("System", default: "System")
        case .english:
            "English"
        case .spanish:
            "Español"
        case .french:
            "Français"
        case .chineseSimplified:
            "简体中文"
        case .chineseTraditional:
            "繁體中文"
        case .japanese:
            "日本語"
        }
    }

    nonisolated static func current(using defaults: UserDefaults = .standard) -> AppLanguage {
        guard
            let rawValue = defaults.string(forKey: storageKey),
            let language = AppLanguage(rawValue: rawValue)
        else {
            return .system
        }
        return language
    }
}

enum AppLocalization {
    nonisolated static let thinkingPlaceholderToken = "__nexus_assistant_pending__"
    nonisolated static let thinkingStoppedToken = "__nexus_assistant_interrupted__"

    nonisolated static func currentLanguage(using defaults: UserDefaults = .standard) -> AppLanguage {
        AppLanguage.current(using: defaults)
    }

    nonisolated static func currentLocale(using defaults: UserDefaults = .standard) -> Locale {
        currentLanguage(using: defaults).locale
    }

    nonisolated static func string(_ key: String, default defaultValue: String? = nil) -> String {
        string(key, default: defaultValue, language: currentLanguage())
    }

    nonisolated static func string(_ key: String, default defaultValue: String? = nil, language: AppLanguage) -> String {
        let fallback = defaultValue ?? key
        guard let localizationCode = language.bundleLocalizationCode else {
            return Bundle.main.localizedString(forKey: key, value: fallback, table: nil)
        }

        if let localizedBundle = localizedBundle(for: localizationCode) {
            return localizedBundle.localizedString(forKey: key, value: fallback, table: nil)
        }

        return Bundle.main.localizedString(forKey: key, value: fallback, table: nil)
    }

    nonisolated static func format(_ key: String, default defaultValue: String, _ arguments: CVarArg...) -> String {
        let format = string(key, default: defaultValue)
        return String(format: format, locale: currentLocale(), arguments: arguments)
    }

    nonisolated static var defaultConversationTitle: String {
        string("New Conversation", default: "New Conversation")
    }

    nonisolated static var defaultPrimaryBranchName: String {
        string("Main", default: "Main")
    }

    nonisolated static func defaultBranchName(number: Int) -> String {
        format("Branch %lld", default: "Branch %lld", number)
    }

    nonisolated static var thinkingPlaceholder: String {
        string("Thinking...", default: "Thinking...")
    }

    nonisolated static var thinkingLabel: String {
        string("Thinking", default: "Thinking")
    }

    nonisolated static var workingThroughResponseLabel: String {
        string("Working through the response…", default: "Working through the response…")
    }

    nonisolated static var thinkingStoppedLabel: String {
        string("Thinking stopped.", default: "Thinking stopped.")
    }

    nonisolated static var generationFailedLabel: String {
        string("Generation failed.", default: "Generation failed.")
    }

    nonisolated static func isThinkingPlaceholderText(_ text: String) -> Bool {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.isEmpty == false else {
            return false
        }

        if normalized == thinkingPlaceholderToken {
            return true
        }

        let placeholderOnly = normalized.replacingOccurrences(of: thinkingPlaceholderToken, with: "")
        if placeholderOnly.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
            return false
        }
        if normalized.contains(thinkingPlaceholderToken) {
            return true
        }

        return AppLanguage.allCases.contains { language in
            string("Thinking...", default: "Thinking...", language: language) == normalized
        }
    }

    nonisolated static func isThinkingStoppedText(_ text: String) -> Bool {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.isEmpty == false else {
            return false
        }

        if normalized == thinkingStoppedToken {
            return true
        }

        return AppLanguage.allCases.contains { language in
            string("Thinking stopped.", default: "Thinking stopped.", language: language) == normalized
        }
    }

    nonisolated static var chatArchiveBaseName: String {
        string("Chat", default: "Chat")
    }

    nonisolated static var noBranchSelected: String {
        string("No branch selected", default: "No branch selected")
    }

    nonisolated private static func localizedBundle(for localizationCode: String) -> Bundle? {
        if let path = Bundle.main.path(forResource: localizationCode, ofType: "lproj") {
            return Bundle(path: path)
        }

        if let fallbackCode = localizationCode.split(separator: "-").first,
           let path = Bundle.main.path(forResource: String(fallbackCode), ofType: "lproj") {
            return Bundle(path: path)
        }

        return nil
    }
}
