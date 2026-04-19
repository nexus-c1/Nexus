import Foundation

extension ConversationDetailView {
    func summarizeToolInput(_ data: Data, toolName: String) -> String? {
        guard let dictionary = jsonDictionary(from: data) else {
            return nil
        }

        switch AgentToolName.resolve(toolName) {
        case .currentDateTime, .currentLocation, .deviceStatus:
            return nil
        case .memory:
            let action = (dictionary["action"] as? String ?? "list").lowercased()
            let scope = (dictionary["scope"] as? String ?? "auto").lowercased()
            return AppLocalization.format("Memory %@ (%@)", default: "Memory %@ (%@)", action, scope)
        case .projectContext:
            return AppLocalization.string("Loading current project context", default: "Loading current project context")
        case .workspaceBrowser:
            let action = (dictionary["action"] as? String ?? "list_projects").lowercased()
            return AppLocalization.format("Workspace browser: %@", default: "Workspace browser: %@", action)
        case .workspaceFileLink:
            if let path = dictionary["path"] as? String, path.isEmpty == false {
                return AppLocalization.format("Linking %@", default: "Linking %@", path)
            }
        case .renderMarkdownPDF:
            if let sourcePath = dictionary["sourcePath"] as? String, sourcePath.isEmpty == false {
                return AppLocalization.format("Rendering %@ to PDF", default: "Rendering %@ to PDF", sourcePath)
            }
            if let outputPath = dictionary["outputPath"] as? String, outputPath.isEmpty == false {
                return AppLocalization.format("Rendering Markdown to %@", default: "Rendering Markdown to %@", outputPath)
            }
        case .searchConversation:
            if let query = dictionary["query"] as? String {
                return AppLocalization.format("Searching for “%@”", default: "Searching for “%@”", query)
            }
        case .conversationContext:
            if let turnCount = dictionary["turnCount"] as? Int {
                return AppLocalization.format("Loading %lld recent turns", default: "Loading %lld recent turns", turnCount)
            }
        case .renameConversationTitle:
            if let title = dictionary["title"] as? String {
                return AppLocalization.format("Proposed title: %@", default: "Proposed title: %@", title)
            }
        case .webRequest:
            let method = (dictionary["method"] as? String ?? "GET").uppercased()
            if let url = dictionary["url"] as? String {
                return "\(method) \(url)"
            }
        case .localShellRuntime:
            let action = (dictionary["action"] as? String ?? "").lowercased()
            switch action {
            case "run_command", "run":
                if let command = dictionary["command"] as? String {
                    return AppLocalization.format("Running %@", default: "Running %@", command)
                }
            case "get_snapshot", "snapshot":
                return AppLocalization.string("Loading shell snapshot", default: "Loading shell snapshot")
            case "list_sessions":
                return AppLocalization.string("Listing shell sessions", default: "Listing shell sessions")
            case "terminate_command", "terminate":
                return AppLocalization.string("Stopping shell command", default: "Stopping shell command")
            case "create_session":
                return AppLocalization.string("Creating shell session", default: "Creating shell session")
            default:
                return AppLocalization.string("Using local shell runtime", default: "Using local shell runtime")
            }
        case .appleReminders:
            let action = (dictionary["action"] as? String ?? "").lowercased()
            switch action {
            case "list":
                if let query = dictionary["query"] as? String, query.isEmpty == false {
                    return AppLocalization.format("Searching reminders for “%@”", default: "Searching reminders for “%@”", query)
                }
                return AppLocalization.string("Listing reminders", default: "Listing reminders")
            case "create":
                if let title = dictionary["title"] as? String {
                    return AppLocalization.format("Creating reminder: %@", default: "Creating reminder: %@", title)
                }
            case "update":
                if let reminderID = dictionary["reminderID"] as? String {
                    return AppLocalization.format("Updating reminder: %@", default: "Updating reminder: %@", reminderID)
                }
            default:
                return AppLocalization.string("Accessing reminders", default: "Accessing reminders")
            }
        case .appleCalendar:
            let action = (dictionary["action"] as? String ?? "").lowercased()
            switch action {
            case "list":
                if let query = dictionary["query"] as? String, query.isEmpty == false {
                    return AppLocalization.format("Searching events for “%@”", default: "Searching events for “%@”", query)
                }
                return AppLocalization.string("Listing calendar events", default: "Listing calendar events")
            case "create":
                if let title = dictionary["title"] as? String {
                    return AppLocalization.format("Creating event: %@", default: "Creating event: %@", title)
                }
            case "update":
                if let eventID = dictionary["eventID"] as? String {
                    return AppLocalization.format("Updating event: %@", default: "Updating event: %@", eventID)
                }
            default:
                return AppLocalization.string("Accessing calendar", default: "Accessing calendar")
            }
        case .appleWallet:
            let action = (dictionary["action"] as? String ?? "").lowercased()
            switch action {
            case "list_templates":
                return AppLocalization.string("Listing Apple Wallet templates", default: "Listing Apple Wallet templates")
            case "list_passes":
                return AppLocalization.string("Listing Apple Wallet passes", default: "Listing Apple Wallet passes")
            case "create_pass":
                if let title = dictionary["title"] as? String {
                    return AppLocalization.format("Creating Apple Wallet pass: %@", default: "Creating Apple Wallet pass: %@", title)
                }
            case "update_pass":
                if let passID = dictionary["passID"] as? String {
                    return AppLocalization.format("Updating Apple Wallet pass: %@", default: "Updating Apple Wallet pass: %@", passID)
                }
            case "export_pass":
                return AppLocalization.string("Exporting Apple Wallet pass", default: "Exporting Apple Wallet pass")
            case "delete_pass":
                return AppLocalization.string("Deleting Apple Wallet pass", default: "Deleting Apple Wallet pass")
            default:
                return AppLocalization.string("Managing Apple Wallet passes", default: "Managing Apple Wallet passes")
            }
        case .divingFishMaimai:
            let action = (dictionary["action"] as? String ?? "").lowercased()
            switch action {
            case "check_connection":
                return AppLocalization.string("Checking Diving Fish maimai connectivity", default: "Checking Diving Fish maimai connectivity")
            case "get_profile":
                return AppLocalization.string("Loading Diving Fish maimai profile", default: "Loading Diving Fish maimai profile")
            case "get_records":
                if let titleQuery = dictionary["titleQuery"] as? String, titleQuery.isEmpty == false {
                    return AppLocalization.format("Searching maimai records for “%@”", default: "Searching maimai records for “%@”", titleQuery)
                }
                return AppLocalization.string("Loading Diving Fish maimai records", default: "Loading Diving Fish maimai records")
            case "query_player":
                if let username = dictionary["username"] as? String, username.isEmpty == false {
                    return AppLocalization.format("Querying maimai player: %@", default: "Querying maimai player: %@", username)
                }
                if let qq = dictionary["qq"] as? String, qq.isEmpty == false {
                    return AppLocalization.format("Querying maimai player QQ: %@", default: "Querying maimai player QQ: %@", qq)
                }
                return AppLocalization.string("Querying maimai player summary", default: "Querying maimai player summary")
            default:
                return AppLocalization.string("Accessing Diving Fish maimai", default: "Accessing Diving Fish maimai")
            }
        case .listDirectory:
            if let path = dictionary["path"] as? String, path.isEmpty == false {
                return AppLocalization.format("Listing %@", default: "Listing %@", path)
            }
            return AppLocalization.string("Listing project root", default: "Listing project root")
        case .findFiles:
            if let pattern = dictionary["pattern"] as? String {
                return AppLocalization.format("Finding files matching %@", default: "Finding files matching %@", pattern)
            }
        case .findTextInFiles:
            if let query = dictionary["query"] as? String {
                return AppLocalization.format("Searching project files for “%@”", default: "Searching project files for “%@”", query)
            }
        case .readFile:
            if let path = dictionary["path"] as? String {
                return AppLocalization.format("Reading %@", default: "Reading %@", path)
            }
        case .createFolder:
            if let path = dictionary["path"] as? String {
                return AppLocalization.format("Creating folder %@", default: "Creating folder %@", path)
            }
        case .createFile:
            if let path = dictionary["path"] as? String {
                return AppLocalization.format("Creating file %@", default: "Creating file %@", path)
            }
        case .editFile:
            if let path = dictionary["path"] as? String {
                return AppLocalization.format("Editing %@", default: "Editing %@", path)
            }
        case .replaceString:
            if let path = dictionary["path"] as? String {
                return AppLocalization.format("Replacing text in %@", default: "Replacing text in %@", path)
            }
        case .applyPatch:
            if let path = dictionary["path"] as? String {
                return AppLocalization.format("Patching %@", default: "Patching %@", path)
            }
        case .none:
            if isReadSkillToolIdentifier(toolName),
               let skillName = dictionary["skillName"] as? String {
                return AppLocalization.format("Loading skill: %@", default: "Loading skill: %@", skillName)
            }
            return nil
        }

        return nil
    }

    func parseInputMetrics(from data: Data, toolName: String) -> [AgentToolMetric]? {
        guard let dictionary = jsonDictionary(from: data) else {
            return nil
        }

        switch AgentToolName.resolve(toolName) {
        case .currentDateTime, .currentLocation, .deviceStatus, .projectContext:
            return nil
        case .memory:
            var metrics: [AgentToolMetric] = []
            if let action = dictionary["action"] as? String {
                metrics.append(AgentToolMetric(id: "action", title: AppLocalization.string("Action", default: "Action"), value: action, symbolName: "slider.horizontal.3"))
            }
            if let scope = dictionary["scope"] as? String {
                metrics.append(AgentToolMetric(id: "scope", title: AppLocalization.string("Scope", default: "Scope"), value: scope, symbolName: "brain"))
            }
            return metrics
        case .workspaceBrowser:
            var metrics: [AgentToolMetric] = []
            if let action = dictionary["action"] as? String {
                metrics.append(AgentToolMetric(id: "action", title: AppLocalization.string("Action", default: "Action"), value: action, symbolName: "square.grid.2x2"))
            }
            if let scope = dictionary["scope"] as? String {
                metrics.append(AgentToolMetric(id: "scope", title: AppLocalization.string("Scope", default: "Scope"), value: scope, symbolName: "line.3.horizontal.decrease.circle"))
            }
            if let query = dictionary["query"] as? String, query.isEmpty == false {
                metrics.append(AgentToolMetric(id: "query", title: AppLocalization.string("Query", default: "Query"), value: query, symbolName: "text.magnifyingglass"))
            }
            return metrics
        case .workspaceFileLink:
            if let path = dictionary["path"] as? String, path.isEmpty == false {
                return [AgentToolMetric(id: "path", title: AppLocalization.string("Path", default: "Path"), value: path, symbolName: "link")]
            }
        case .renderMarkdownPDF:
            var metrics: [AgentToolMetric] = []
            if let outputPath = dictionary["outputPath"] as? String, outputPath.isEmpty == false {
                metrics.append(AgentToolMetric(id: "outputPath", title: AppLocalization.string("Output", default: "Output"), value: outputPath, symbolName: "doc.richtext"))
            }
            if let sourcePath = dictionary["sourcePath"] as? String, sourcePath.isEmpty == false {
                metrics.append(AgentToolMetric(id: "sourcePath", title: AppLocalization.string("Source", default: "Source"), value: sourcePath, symbolName: "doc.text"))
            } else if let markdown = dictionary["markdown"] as? String, markdown.isEmpty == false {
                metrics.append(AgentToolMetric(id: "mode", title: AppLocalization.string("Mode", default: "Mode"), value: AppLocalization.string("Inline Markdown", default: "Inline Markdown"), symbolName: "text.alignleft"))
            }
            return metrics
        case .webRequest:
            var metrics: [AgentToolMetric] = []
            if let method = dictionary["method"] as? String {
                metrics.append(AgentToolMetric(id: "method", title: AppLocalization.string("Method", default: "Method"), value: method.uppercased(), symbolName: "arrow.left.arrow.right"))
            }
            if let url = dictionary["url"] as? String {
                metrics.append(AgentToolMetric(id: "url", title: "URL", value: url, symbolName: "link"))
            }
            return metrics
        case .searchConversation:
            var metrics: [AgentToolMetric] = []
            if let query = dictionary["query"] as? String {
                metrics.append(AgentToolMetric(id: "query", title: AppLocalization.string("Query", default: "Query"), value: query, symbolName: "text.magnifyingglass"))
            }
            if let limit = dictionary["limit"] as? Int {
                metrics.append(AgentToolMetric(id: "limit", title: AppLocalization.string("Limit", default: "Limit"), value: "\(limit)", symbolName: "number"))
            }
            return metrics
        case .conversationContext:
            if let turnCount = dictionary["turnCount"] as? Int {
                return [AgentToolMetric(id: "turnCount", title: AppLocalization.string("Turns", default: "Turns"), value: "\(turnCount)", symbolName: "text.line.first.and.arrowtriangle.forward")]
            }
        case .renameConversationTitle:
            if let title = dictionary["title"] as? String {
                return [AgentToolMetric(id: "title", title: AppLocalization.string("Title", default: "Title"), value: title, symbolName: "pencil.line")]
            }
        case .localShellRuntime:
            var metrics: [AgentToolMetric] = []
            if let action = dictionary["action"] as? String {
                metrics.append(AgentToolMetric(id: "action", title: AppLocalization.string("Action", default: "Action"), value: action, symbolName: "terminal"))
            }
            if let input = dictionary["input"] as? String ?? dictionary["command"] as? String, input.isEmpty == false {
                metrics.append(AgentToolMetric(id: "input", title: AppLocalization.string("Input", default: "Input"), value: input, symbolName: "terminal"))
            }
            if let sessionID = dictionary["sessionID"] as? String ?? dictionary["session_id"] as? String {
                metrics.append(AgentToolMetric(id: "sessionID", title: AppLocalization.string("Session", default: "Session"), value: sessionID, symbolName: "square.stack"))
            }
            if let cursor = dictionary["cursor"] as? Int {
                metrics.append(AgentToolMetric(id: "cursor", title: AppLocalization.string("Cursor", default: "Cursor"), value: "\(cursor)", symbolName: "number"))
            }
            return metrics
        case .appleReminders:
            var metrics: [AgentToolMetric] = []
            if let action = dictionary["action"] as? String {
                metrics.append(AgentToolMetric(id: "action", title: AppLocalization.string("Action", default: "Action"), value: action, symbolName: "slider.horizontal.3"))
            }
            if let listName = dictionary["listName"] as? String {
                metrics.append(AgentToolMetric(id: "listName", title: AppLocalization.string("List", default: "List"), value: listName, symbolName: "list.bullet"))
            }
            if let query = dictionary["query"] as? String, query.isEmpty == false {
                metrics.append(AgentToolMetric(id: "query", title: AppLocalization.string("Query", default: "Query"), value: query, symbolName: "text.magnifyingglass"))
            }
            if let title = dictionary["title"] as? String, title.isEmpty == false {
                metrics.append(AgentToolMetric(id: "title", title: AppLocalization.string("Title", default: "Title"), value: title, symbolName: "checklist"))
            }
            if let reminderID = dictionary["reminderID"] as? String, reminderID.isEmpty == false {
                metrics.append(AgentToolMetric(id: "reminderID", title: AppLocalization.string("Reminder ID", default: "Reminder ID"), value: reminderID, symbolName: "number"))
            }
            return metrics
        case .appleCalendar:
            var metrics: [AgentToolMetric] = []
            if let action = dictionary["action"] as? String {
                metrics.append(AgentToolMetric(id: "action", title: AppLocalization.string("Action", default: "Action"), value: action, symbolName: "slider.horizontal.3"))
            }
            if let calendarName = dictionary["calendarName"] as? String {
                metrics.append(AgentToolMetric(id: "calendarName", title: AppLocalization.string("Calendar", default: "Calendar"), value: calendarName, symbolName: "calendar"))
            }
            if let title = dictionary["title"] as? String, title.isEmpty == false {
                metrics.append(AgentToolMetric(id: "title", title: AppLocalization.string("Title", default: "Title"), value: title, symbolName: "calendar.badge.plus"))
            }
            if let eventID = dictionary["eventID"] as? String, eventID.isEmpty == false {
                metrics.append(AgentToolMetric(id: "eventID", title: AppLocalization.string("Event ID", default: "Event ID"), value: eventID, symbolName: "number"))
            }
            return metrics
        case .appleWallet:
            var metrics: [AgentToolMetric] = []
            if let action = dictionary["action"] as? String {
                metrics.append(AgentToolMetric(id: "action", title: AppLocalization.string("Action", default: "Action"), value: action, symbolName: "slider.horizontal.3"))
            }
            if let templateID = dictionary["templateID"] as? String, templateID.isEmpty == false {
                metrics.append(AgentToolMetric(id: "templateID", title: AppLocalization.string("Template", default: "Template"), value: templateID, symbolName: "wallet.pass"))
            }
            if let title = dictionary["title"] as? String, title.isEmpty == false {
                metrics.append(AgentToolMetric(id: "title", title: AppLocalization.string("Title", default: "Title"), value: title, symbolName: "textformat"))
            }
            if let passID = dictionary["passID"] as? String, passID.isEmpty == false {
                metrics.append(AgentToolMetric(id: "passID", title: AppLocalization.string("Pass ID", default: "Pass ID"), value: passID, symbolName: "number"))
            }
            return metrics
        case .divingFishMaimai:
            var metrics: [AgentToolMetric] = []
            if let action = dictionary["action"] as? String {
                metrics.append(AgentToolMetric(id: "action", title: AppLocalization.string("Action", default: "Action"), value: action, symbolName: "slider.horizontal.3"))
            }
            if let username = dictionary["username"] as? String, username.isEmpty == false {
                metrics.append(AgentToolMetric(id: "username", title: AppLocalization.string("Username", default: "Username"), value: username, symbolName: "person"))
            }
            if let qq = dictionary["qq"] as? String, qq.isEmpty == false {
                metrics.append(AgentToolMetric(id: "qq", title: "QQ", value: qq, symbolName: "number"))
            }
            if let limit = dictionary["limit"] as? Int {
                metrics.append(AgentToolMetric(id: "limit", title: AppLocalization.string("Limit", default: "Limit"), value: "\(limit)", symbolName: "number"))
            }
            return metrics
        case .listDirectory, .findFiles, .findTextInFiles, .readFile, .createFolder, .createFile, .editFile, .replaceString, .applyPatch:
            var metrics: [AgentToolMetric] = []
            if let path = dictionary["path"] as? String, path.isEmpty == false {
                metrics.append(AgentToolMetric(id: "path", title: AppLocalization.string("Path", default: "Path"), value: path, symbolName: "folder"))
            }
            if let pattern = dictionary["pattern"] as? String, pattern.isEmpty == false {
                metrics.append(AgentToolMetric(id: "pattern", title: AppLocalization.string("Pattern", default: "Pattern"), value: pattern, symbolName: "doc.text.magnifyingglass"))
            }
            if let query = dictionary["query"] as? String, query.isEmpty == false {
                metrics.append(AgentToolMetric(id: "query", title: AppLocalization.string("Query", default: "Query"), value: query, symbolName: "text.magnifyingglass"))
            }
            if let limit = dictionary["limit"] as? Int {
                metrics.append(AgentToolMetric(id: "limit", title: AppLocalization.string("Limit", default: "Limit"), value: "\(limit)", symbolName: "number"))
            }
            return metrics
        case .none:
            if isReadSkillToolIdentifier(toolName),
               let skillName = dictionary["skillName"] as? String {
                return [AgentToolMetric(id: "skillName", title: AppLocalization.string("Skill", default: "Skill"), value: skillName, symbolName: "sparkles")]
            }
            return nil
        }

        return nil
    }
}
