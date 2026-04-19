import Foundation

extension ConversationDetailView {
    func parseMetrics(from data: Data, toolName: String) -> [AgentToolMetric]? {
        guard let dictionary = jsonDictionary(from: data),
              let value = dictionary["value"] else {
            return nil
        }

        switch AgentToolName.resolve(toolName) {
        case .deviceStatus:
            if let report = value as? String {
                return report
                    .split(separator: "\n")
                    .compactMap { line -> AgentToolMetric? in
                        let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
                        guard parts.count == 2 else {
                            return nil
                        }
                        let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                        let metricValue = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                        guard key.isEmpty == false, metricValue.isEmpty == false else {
                            return nil
                        }
                        return AgentToolMetric(
                            id: key,
                            title: key,
                            value: metricValue,
                            symbolName: metricSymbolName(for: key)
                        )
                    }
            }
        case .projectContext:
            if let report = value as? String {
                let interestingPrefixes = [
                    "Project:",
                    "Storage:",
                    "Workspace file count:",
                    "Project conversation count:",
                ]
                let metrics = report
                    .split(separator: "\n")
                    .compactMap { line -> AgentToolMetric? in
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard interestingPrefixes.contains(where: { trimmed.hasPrefix($0) }) else {
                            return nil
                        }
                        let parts = trimmed.split(separator: ":", maxSplits: 1).map(String.init)
                        guard parts.count == 2 else {
                            return nil
                        }
                        let title = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                        let metricValue = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                        return AgentToolMetric(
                            id: title,
                            title: title,
                            value: metricValue,
                            symbolName: title.localizedCaseInsensitiveContains("file") ? "doc.text" : "folder"
                        )
                    }
                if metrics.isEmpty == false {
                    return metrics
                }
            }
        case .memory:
            if let report = value as? String {
                let interestingPrefixes = [
                    "Memory scope:",
                    "Project:",
                    "Action:",
                    "Entries:",
                    "Entry:",
                    "Added entry:",
                    "Deleted entry:",
                    "Total entries:",
                    "Remaining entries:",
                ]
                let metrics = report
                    .split(separator: "\n")
                    .compactMap { line -> AgentToolMetric? in
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard interestingPrefixes.contains(where: { trimmed.hasPrefix($0) }) else {
                            return nil
                        }
                        let parts = trimmed.split(separator: ":", maxSplits: 1).map(String.init)
                        guard parts.count == 2 else {
                            return nil
                        }
                        let title = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                        let metricValue = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                        return AgentToolMetric(
                            id: title,
                            title: title,
                            value: metricValue,
                            symbolName: title.localizedCaseInsensitiveContains("scope") ? "brain" : "folder"
                        )
                    }
                if metrics.isEmpty == false {
                    return metrics
                }
            }
        case .workspaceBrowser:
            if let report = value as? String {
                let interestingPrefixes = [
                    "Project:",
                    "Conversation:",
                    "ID:",
                    "Updated:",
                ]
                let metrics = report
                    .split(separator: "\n")
                    .compactMap { line -> AgentToolMetric? in
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard interestingPrefixes.contains(where: { trimmed.hasPrefix($0) }) else {
                            return nil
                        }
                        let parts = trimmed.split(separator: ":", maxSplits: 1).map(String.init)
                        guard parts.count == 2 else {
                            return nil
                        }
                        let title = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                        let metricValue = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                        return AgentToolMetric(id: title, title: title, value: metricValue, symbolName: "square.grid.2x2")
                    }
                if metrics.isEmpty == false {
                    return metrics
                }
            }
        case .currentDateTime:
            if let timestamp = value as? String {
                return [AgentToolMetric(id: "time", title: AppLocalization.string("Timestamp", default: "Timestamp"), value: timestamp, symbolName: "clock")]
            }
        case .currentLocation:
            var metrics: [AgentToolMetric] = []
            if let latitude = dictionary["latitude"] as? Double {
                metrics.append(
                    AgentToolMetric(
                        id: "latitude",
                        title: AppLocalization.string("Latitude", default: "Latitude"),
                        value: String(latitude),
                        symbolName: "location.north.line"
                    )
                )
            }
            if let longitude = dictionary["longitude"] as? Double {
                metrics.append(
                    AgentToolMetric(
                        id: "longitude",
                        title: AppLocalization.string("Longitude", default: "Longitude"),
                        value: String(longitude),
                        symbolName: "location"
                    )
                )
            }
            if let horizontalAccuracy = dictionary["horizontalAccuracyMeters"] as? Double {
                metrics.append(
                    AgentToolMetric(
                        id: "horizontalAccuracyMeters",
                        title: AppLocalization.string("Accuracy", default: "Accuracy"),
                        value: AppLocalization.format("%@ m", default: "%@ m", String(horizontalAccuracy)),
                        symbolName: "scope"
                    )
                )
            }
            if let timestamp = dictionary["timestamp"] as? String {
                metrics.append(
                    AgentToolMetric(
                        id: "timestamp",
                        title: AppLocalization.string("Timestamp", default: "Timestamp"),
                        value: timestamp,
                        symbolName: "clock"
                    )
                )
            }
            if metrics.isEmpty == false {
                return metrics
            }
        case .appleReminders:
            if let count = dictionary["count"] as? Int {
                return [AgentToolMetric(id: "count", title: AppLocalization.string("Count", default: "Count"), value: "\(count)", symbolName: "checklist")]
            }
        case .appleCalendar:
            if let count = dictionary["count"] as? Int {
                return [AgentToolMetric(id: "count", title: AppLocalization.string("Count", default: "Count"), value: "\(count)", symbolName: "calendar")]
            }
        case .appleWallet:
            if let count = dictionary["count"] as? Int {
                return [AgentToolMetric(id: "count", title: AppLocalization.string("Count", default: "Count"), value: "\(count)", symbolName: "wallet.pass")]
            }
        case .divingFishMaimai:
            var metrics: [AgentToolMetric] = []
            if let username = dictionary["username"] as? String, username.isEmpty == false {
                metrics.append(AgentToolMetric(id: "username", title: AppLocalization.string("Username", default: "Username"), value: username, symbolName: "person"))
            }
            if let nickname = dictionary["nickname"] as? String, nickname.isEmpty == false {
                metrics.append(AgentToolMetric(id: "nickname", title: AppLocalization.string("Nickname", default: "Nickname"), value: nickname, symbolName: "person.text.rectangle"))
            }
            if let rating = dictionary["rating"] as? Int {
                metrics.append(AgentToolMetric(id: "rating", title: AppLocalization.string("Rating", default: "Rating"), value: "\(rating)", symbolName: "chart.bar"))
            }
            if let matchCount = dictionary["matchCount"] as? Int {
                metrics.append(AgentToolMetric(id: "matchCount", title: AppLocalization.string("Matches", default: "Matches"), value: "\(matchCount)", symbolName: "music.note.list"))
            } else if let recordCount = dictionary["recordCount"] as? Int {
                metrics.append(AgentToolMetric(id: "recordCount", title: AppLocalization.string("Records", default: "Records"), value: "\(recordCount)", symbolName: "music.note.list"))
            }
            if let authenticated = dictionary["authenticated"] as? Bool {
                metrics.append(AgentToolMetric(id: "authenticated", title: AppLocalization.string("Authenticated", default: "Authenticated"), value: authenticated ? AppLocalization.string("Yes", default: "Yes") : AppLocalization.string("No", default: "No"), symbolName: "checkmark.shield"))
            }
            if metrics.isEmpty == false {
                return metrics
            }
        default:
            if let text = value as? String,
               text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                return [AgentToolMetric(id: "value", title: AppLocalization.string("Result", default: "Result"), value: String(text.prefix(240)), symbolName: displaySymbolName(for: toolName))]
            }
        }

        return nil
    }

    func metricSymbolName(for key: String) -> String {
        let normalized = key.lowercased()
        if normalized.contains("battery") {
            return "battery.100"
        }
        if normalized.contains("storage") || normalized.contains("disk") {
            return "internaldrive"
        }
        if normalized.contains("memory") {
            return "memorychip"
        }
        if normalized.contains("thermal") {
            return "thermometer.medium"
        }
        if normalized.contains("volume") {
            return "speaker.wave.2"
        }
        if normalized.contains("language") || normalized.contains("locale") {
            return "character.book.closed"
        }
        if normalized.contains("time") || normalized.contains("uptime") {
            return "clock"
        }
        if normalized.contains("processor") {
            return "cpu"
        }
        if normalized.contains("orientation") {
            return "rotate.right"
        }
        if normalized.contains("brightness") {
            return "sun.max"
        }
        return "sparkles"
    }

    func jsonDictionary(from data: Data) -> [String: Any]? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let dictionary = object as? [String: Any] else {
            return nil
        }
        return dictionary
    }
}
