import Foundation

enum AttachmentAutoReadSettings {
    nonisolated static let ocrLanguagePriorityStorageKey = "debug.attachmentOCRLanguagePriority"
    nonisolated static let defaultOCRLanguagePriority = ["en-US", "zh-Hans"]

    nonisolated static func preferredOCRLanguages(userDefaults: UserDefaults = .standard) -> [String] {
        let storedValue = userDefaults.string(forKey: ocrLanguagePriorityStorageKey)
        let parsed = parseLanguagePriorityList(storedValue)
        return parsed.isEmpty ? defaultOCRLanguagePriority : parsed
    }

    nonisolated static func normalizedOCRLanguagePriorityString(_ rawValue: String) -> String {
        let parsed = parseLanguagePriorityList(rawValue)
        let resolved = parsed.isEmpty ? defaultOCRLanguagePriority : parsed
        return resolved.joined(separator: ", ")
    }

    nonisolated static func parseLanguagePriorityList(_ rawValue: String?) -> [String] {
        guard let rawValue else {
            return []
        }

        var seen: Set<String> = []
        return rawValue
            .split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter {
                guard !$0.isEmpty else {
                    return false
                }
                return seen.insert($0).inserted
            }
    }
}

enum AttachmentAutoReadService {
    nonisolated static func renderedModelInputText(message: String, attachments: [ConversationAttachment]) -> String {
        ConversationAttachment.renderedModelInputText(message: message, attachments: attachments)
    }
}
