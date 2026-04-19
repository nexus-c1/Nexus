import Foundation
import Security
#if canImport(FoundationModels)
import FoundationModels

enum DivingFishMaimaiToolError: LocalizedError {
    case invalidAction
    case missingSavedUsername
    case missingSavedPassword
    case missingPublicQueryTarget
    case invalidHTTPResponse
    case invalidCredentials
    case missingJWTToken
    case httpFailure(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidAction:
            return AppLocalization.string(
                "The Diving Fish maimai action is invalid.",
                default: "The Diving Fish maimai action is invalid."
            )
        case .missingSavedUsername:
            return AppLocalization.string(
                "Set a Diving Fish maimai username in tool settings first.",
                default: "Set a Diving Fish maimai username in tool settings first."
            )
        case .missingSavedPassword:
            return AppLocalization.string(
                "Set a Diving Fish maimai password in tool settings first.",
                default: "Set a Diving Fish maimai password in tool settings first."
            )
        case .missingPublicQueryTarget:
            return AppLocalization.string(
                "Provide a username or QQ number, or save a default username in tool settings.",
                default: "Provide a username or QQ number, or save a default username in tool settings."
            )
        case .invalidHTTPResponse:
            return AppLocalization.string(
                "The Diving Fish maimai server returned a non-HTTP response.",
                default: "The Diving Fish maimai server returned a non-HTTP response."
            )
        case .invalidCredentials:
            return AppLocalization.string(
                "The saved Diving Fish maimai credentials were rejected.",
                default: "The saved Diving Fish maimai credentials were rejected."
            )
        case .missingJWTToken:
            return AppLocalization.string(
                "Login succeeded but no jwt_token cookie was returned.",
                default: "Login succeeded but no jwt_token cookie was returned."
            )
        case .httpFailure(let statusCode, let preview):
            let trimmedPreview = preview.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmedPreview.isEmpty
                ? AppLocalization.format(
                    "The Diving Fish maimai server returned HTTP %lld.",
                    default: "The Diving Fish maimai server returned HTTP %lld.",
                    statusCode
                )
                : AppLocalization.format(
                    "The Diving Fish maimai server returned HTTP %lld: %@",
                    default: "The Diving Fish maimai server returned HTTP %lld: %@",
                    statusCode,
                    trimmedPreview
                )
        }
    }
}

enum DivingFishMaimaiCredentialStore {
    private static let service = (Bundle.main.bundleIdentifier ?? "com.nexus.Nexus") + ".diving-fish-maimai"
    private static let passwordAccount = "password"

    static func savePassword(_ password: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: passwordAccount
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: Data(password.utf8)
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var insertQuery = query
            insertQuery[kSecValueData as String] = Data(password.utf8)
            SecItemAdd(insertQuery as CFDictionary, nil)
        }
    }

    static func loadPassword() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: passwordAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let password = String(data: data, encoding: .utf8),
              password.isEmpty == false else {
            return nil
        }
        return password
    }

    static func deletePassword() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: passwordAccount
        ]
        SecItemDelete(query as CFDictionary)
    }
}

struct DivingFishMaimaiTool: Tool {
    let name = AgentToolName.divingFishMaimai.rawValue
    let description = "Query Diving Fish maimai using saved account credentials or public player summary lookup."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Action to perform: check_connection, get_profile, get_records, or query_player")
        var action: String

        @Guide(description: "Optional username for query_player. Defaults to the saved username.")
        var username: String?

        @Guide(description: "Optional QQ number for query_player")
        var qq: String?

        @Guide(description: "When query_player is used, request b50 data instead of b40.")
        var b50: Bool?

        @Guide(description: "Optional case-insensitive song title filter for record results")
        var titleQuery: String?

        @Guide(description: "Optional chart type filter: DX or SD")
        var songType: String?

        @Guide(description: "Optional difficulty label filter such as Basic, Advanced, Expert, Master, or Re:Master")
        var levelLabel: String?

        @Guide(description: "Maximum number of records to return after filtering")
        var limit: Int?

        @Guide(description: "Optional sort order: rating_desc, achievements_desc, title_asc, or title_desc")
        var sortBy: String?
    }

    func call(arguments: Arguments) async throws -> String {
        let inputJSON = try JSONSerialization.data(
            withJSONObject: sanitizedRequestObject(arguments: arguments),
            options: [.sortedKeys]
        )
        let toolCallID = try? await bridge.startToolCall(name: name, inputJSON: inputJSON)
        do {
            let execution = try await DivingFishMaimaiService.execute(
                arguments: arguments,
                savedUsername: bridge.toolConfiguration.divingFishMaimaiUsername
            )
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: execution.auditJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: execution.resultSummary
                )
            }
            return execution.modelOutput
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .divingFishMaimai,
                fallbackReason: AppLocalization.string(
                    "Check the saved credentials or try a public player query instead.",
                    default: "Check the saved credentials or try a public player query instead."
                ),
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

    private func sanitizedRequestObject(arguments: Arguments) -> [String: Any] {
        var object: [String: Any] = [
            "action": arguments.action
        ]
        if let username = arguments.username, username.isEmpty == false {
            object["username"] = username
        }
        if let qq = arguments.qq, qq.isEmpty == false {
            object["qq"] = qq
        }
        if let b50 = arguments.b50 {
            object["b50"] = b50
        }
        if let titleQuery = arguments.titleQuery, titleQuery.isEmpty == false {
            object["titleQuery"] = titleQuery
        }
        if let songType = arguments.songType, songType.isEmpty == false {
            object["songType"] = songType
        }
        if let levelLabel = arguments.levelLabel, levelLabel.isEmpty == false {
            object["levelLabel"] = levelLabel
        }
        if let limit = arguments.limit {
            object["limit"] = limit
        }
        if let sortBy = arguments.sortBy, sortBy.isEmpty == false {
            object["sortBy"] = sortBy
        }
        return object
    }
}

struct DivingFishMaimaiExecutionResult: Sendable {
    let modelOutput: String
    let resultSummary: String
    let auditJSON: Data
}

enum DivingFishMaimaiService {
    private static let baseURL = URL(string: "https://www.diving-fish.com/api/maimaidxprober")!

    static func verifySavedCredentials(username: String, password: String) async throws -> [String: Any] {
        let session = makeSession()
        let alivePayload = try await performRequest(session: session, path: "alive_check", method: "GET", jsonBody: nil)
        _ = try await login(session: session, username: username, password: password)
        let profilePayload = try await performRequest(session: session, path: "player/profile", method: "GET", jsonBody: nil)
        let sanitizedProfile = sanitizeProfile(profilePayload)

        return [
            "value": AppLocalization.format(
                "Connected as %@.",
                default: "Connected as %@.",
                sanitizedProfile["nickname"] as? String ?? username
            ),
            "authenticated": true,
            "message": (alivePayload["message"] as? String) ?? "ok",
            "username": sanitizedProfile["username"] as? String ?? username,
            "nickname": sanitizedProfile["nickname"] as? String ?? "",
            "hasSavedPassword": true
        ]
    }

    static func execute(arguments: DivingFishMaimaiTool.Arguments, savedUsername: String) async throws -> DivingFishMaimaiExecutionResult {
        let action = arguments.action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch action {
        case "check_connection":
            return try await executeCheckConnection(savedUsername: savedUsername)
        case "get_profile":
            return try await executeGetProfile(savedUsername: savedUsername)
        case "get_records":
            return try await executeGetRecords(arguments: arguments, savedUsername: savedUsername)
        case "query_player":
            return try await executeQueryPlayer(arguments: arguments, savedUsername: savedUsername)
        default:
            throw DivingFishMaimaiToolError.invalidAction
        }
    }

    private static func executeCheckConnection(savedUsername: String) async throws -> DivingFishMaimaiExecutionResult {
        let username = try resolvedSavedUsername(savedUsername)
        let password = try resolvedSavedPassword()
        let payload = try await verifySavedCredentials(username: username, password: password)
        let text = prettyJSONString(payload)
        return DivingFishMaimaiExecutionResult(
            modelOutput: text,
            resultSummary: AppLocalization.format("Connected as %@", default: "Connected as %@", payload["nickname"] as? String ?? username),
            auditJSON: try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        )
    }

    private static func executeGetProfile(savedUsername: String) async throws -> DivingFishMaimaiExecutionResult {
        let username = try resolvedSavedUsername(savedUsername)
        let password = try resolvedSavedPassword()
        let session = makeSession()
        _ = try await login(session: session, username: username, password: password)
        let rawProfile = try await performRequest(session: session, path: "player/profile", method: "GET", jsonBody: nil)
        let profile = sanitizeProfile(rawProfile)
        let nickname = profile["nickname"] as? String ?? username
        let text = prettyJSONString(profile)
        let auditPayload: [String: Any] = [
            "value": AppLocalization.format("Loaded profile for %@", default: "Loaded profile for %@", nickname),
            "username": profile["username"] as? String ?? username,
            "nickname": nickname,
            "plate": profile["plate"] as? String ?? "",
            "privacy": profile["privacy"] as? Bool ?? false,
            "mask": profile["mask"] as? Bool ?? false,
            "hasImportToken": (rawProfile["import_token"] as? String)?.isEmpty == false
        ]
        return DivingFishMaimaiExecutionResult(
            modelOutput: text,
            resultSummary: AppLocalization.format("Loaded profile for %@", default: "Loaded profile for %@", nickname),
            auditJSON: try JSONSerialization.data(withJSONObject: auditPayload, options: [.sortedKeys])
        )
    }

    private static func executeGetRecords(arguments: DivingFishMaimaiTool.Arguments, savedUsername: String) async throws -> DivingFishMaimaiExecutionResult {
        let username = try resolvedSavedUsername(savedUsername)
        let password = try resolvedSavedPassword()
        let session = makeSession()
        _ = try await login(session: session, username: username, password: password)
        let payload = try await performRequest(session: session, path: "player/records", method: "GET", jsonBody: nil)
        return try makeFilteredRecordsResult(
            payload: payload,
            fallbackUsername: username,
            arguments: arguments,
            summaryFormat: AppLocalization.string("Loaded %lld of %lld maimai records.", default: "Loaded %lld of %lld maimai records.")
        )
    }

    private static func executeQueryPlayer(arguments: DivingFishMaimaiTool.Arguments, savedUsername: String) async throws -> DivingFishMaimaiExecutionResult {
        let targetUsername = arguments.username?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let targetQQ = arguments.qq?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedUsername = targetUsername.isEmpty ? savedUsername.trimmingCharacters(in: .whitespacesAndNewlines) : targetUsername
        guard resolvedUsername.isEmpty == false || targetQQ.isEmpty == false else {
            throw DivingFishMaimaiToolError.missingPublicQueryTarget
        }

        var body = [String: Any]()
        if resolvedUsername.isEmpty == false {
            body["username"] = resolvedUsername
        }
        if targetQQ.isEmpty == false {
            body["qq"] = targetQQ
        }
        if arguments.b50 ?? true {
            body["b50"] = "1"
        }

        let payload = try await performRequest(session: nil, path: "query/player", method: "POST", jsonBody: body)
        return try makeFilteredRecordsResult(
            payload: sanitizeProfile(payload),
            fallbackUsername: resolvedUsername.isEmpty ? targetQQ : resolvedUsername,
            arguments: arguments,
            summaryFormat: AppLocalization.string("Loaded %lld of %lld public maimai records.", default: "Loaded %lld of %lld public maimai records.")
        )
    }

    private static func makeFilteredRecordsResult(
        payload: [String: Any],
        fallbackUsername: String,
        arguments: DivingFishMaimaiTool.Arguments,
        summaryFormat: String
    ) throws -> DivingFishMaimaiExecutionResult {
        let allRecords = extractRecords(from: payload)
        let filteredRecords = filterRecords(allRecords, arguments: arguments)
        let limitedRecords = Array(filteredRecords.prefix(max(arguments.limit ?? 50, 1)))
        let username = (payload["username"] as? String)?.nilIfEmpty ?? fallbackUsername
        let nickname = (payload["nickname"] as? String)?.nilIfEmpty ?? username
        let rating = payload["rating"] as? Int ?? 0
        let response: [String: Any] = [
            "username": username,
            "nickname": nickname,
            "rating": rating,
            "recordsReturned": limitedRecords,
            "totalRecordCount": allRecords.count,
            "filteredRecordCount": filteredRecords.count
        ]
        let text = prettyJSONString(response)
        let resultSummary = String(
            format: summaryFormat,
            locale: Locale(identifier: "en_US_POSIX"),
            limitedRecords.count,
            allRecords.count
        )
        let auditPayload: [String: Any] = [
            "value": resultSummary,
            "username": username,
            "nickname": nickname,
            "rating": rating,
            "recordCount": allRecords.count,
            "matchCount": filteredRecords.count
        ]
        return DivingFishMaimaiExecutionResult(
            modelOutput: text,
            resultSummary: resultSummary,
            auditJSON: try JSONSerialization.data(withJSONObject: auditPayload, options: [.sortedKeys])
        )
    }

    private static func resolvedSavedUsername(_ savedUsername: String) throws -> String {
        let normalized = savedUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.isEmpty == false else {
            throw DivingFishMaimaiToolError.missingSavedUsername
        }
        return normalized
    }

    private static func resolvedSavedPassword() throws -> String {
        guard let password = DivingFishMaimaiCredentialStore.loadPassword(),
              password.isEmpty == false else {
            throw DivingFishMaimaiToolError.missingSavedPassword
        }
        return password
    }

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = true
        configuration.httpCookieAcceptPolicy = .always
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration)
    }

    private static func login(session: URLSession, username: String, password: String) async throws -> String {
        let payload = [
            "username": username,
            "password": password
        ]
        var request = URLRequest(url: baseURL.appendingPathComponent("login"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20
        request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [])

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DivingFishMaimaiToolError.invalidHTTPResponse
        }
        guard httpResponse.statusCode == 200 else {
            if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
                throw DivingFishMaimaiToolError.invalidCredentials
            }
            throw DivingFishMaimaiToolError.httpFailure(httpResponse.statusCode, responsePreview(from: data))
        }

        let cookieStorage = session.configuration.httpCookieStorage
        let jwtToken = cookieStorage?.cookies?.first(where: { $0.name == "jwt_token" })?.value
        guard let jwtToken, jwtToken.isEmpty == false else {
            throw DivingFishMaimaiToolError.missingJWTToken
        }
        return jwtToken
    }

    private static func performRequest(
        session: URLSession?,
        path: String,
        method: String,
        jsonBody: [String: Any]?
    ) async throws -> [String: Any] {
        let activeSession = session ?? URLSession.shared
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        if let jsonBody {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: jsonBody, options: [])
        }

        let (data, response) = try await activeSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DivingFishMaimaiToolError.invalidHTTPResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
                let preview = responsePreview(from: data)
                if preview.localizedCaseInsensitiveContains("token") || preview.localizedCaseInsensitiveContains("credential") {
                    throw DivingFishMaimaiToolError.invalidCredentials
                }
            }
            throw DivingFishMaimaiToolError.httpFailure(httpResponse.statusCode, responsePreview(from: data))
        }

        let object = try JSONSerialization.jsonObject(with: data, options: [])
        if let dictionary = object as? [String: Any] {
            return dictionary
        }
        if let array = object as? [Any] {
            return ["items": array, "count": array.count]
        }
        return ["value": String(decoding: data, as: UTF8.self)]
    }

    private static func responsePreview(from data: Data) -> String {
        String(decoding: data.prefix(240), as: UTF8.self)
    }

    private static func sanitizeProfile(_ payload: [String: Any]) -> [String: Any] {
        var sanitized = payload
        if sanitized["import_token"] != nil {
            sanitized["import_token"] = AppLocalization.string("[redacted]", default: "[redacted]")
        }
        if sanitized["bind_qq"] != nil {
            sanitized["bind_qq"] = AppLocalization.string("[redacted]", default: "[redacted]")
        }
        if sanitized["qq_channel_uid"] != nil {
            sanitized["qq_channel_uid"] = AppLocalization.string("[redacted]", default: "[redacted]")
        }
        return sanitized
    }

    private static func extractRecords(from payload: [String: Any]) -> [[String: Any]] {
        if let records = payload["records"] as? [[String: Any]] {
            return records
        }
        if let recordsObject = payload["records"] as? [String: Any] {
            return recordsObject.values.compactMap { $0 as? [[String: Any]] }.flatMap { $0 }
        }
        if let charts = payload["charts"] as? [String: Any] {
            return charts.values.compactMap { $0 as? [[String: Any]] }.flatMap { $0 }
        }
        if let items = payload["items"] as? [[String: Any]] {
            return items
        }
        return []
    }

    private static func filterRecords(
        _ records: [[String: Any]],
        arguments: DivingFishMaimaiTool.Arguments
    ) -> [[String: Any]] {
        let titleQuery = arguments.titleQuery?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let songType = arguments.songType?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        let levelLabel = arguments.levelLabel?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""

        let filtered = records.filter { record in
            if titleQuery.isEmpty == false {
                let title = (record["title"] as? String ?? "")
                guard title.localizedCaseInsensitiveContains(titleQuery) else {
                    return false
                }
            }
            if songType.isEmpty == false {
                let type = (record["type"] as? String ?? "").uppercased()
                guard type == songType else {
                    return false
                }
            }
            if levelLabel.isEmpty == false {
                let label = (record["level_label"] as? String ?? "").lowercased()
                guard label == levelLabel else {
                    return false
                }
            }
            return true
        }

        switch arguments.sortBy?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "title_asc":
            return filtered.sorted {
                (($0["title"] as? String) ?? "").localizedCaseInsensitiveCompare(($1["title"] as? String) ?? "") == .orderedAscending
            }
        case "title_desc":
            return filtered.sorted {
                (($0["title"] as? String) ?? "").localizedCaseInsensitiveCompare(($1["title"] as? String) ?? "") == .orderedDescending
            }
        case "achievements_desc":
            return filtered.sorted { numericValue($0["achievements"]) > numericValue($1["achievements"]) }
        case "rating_desc", nil, "":
            return filtered.sorted { numericValue($0["ra"]) > numericValue($1["ra"]) }
        default:
            return filtered
        }
    }

    private static func numericValue(_ any: Any?) -> Double {
        switch any {
        case let value as Double:
            value
        case let value as Int:
            Double(value)
        case let value as NSNumber:
            value.doubleValue
        default:
            0
        }
    }

    private static func prettyJSONString(_ object: Any) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return String(describing: object)
        }
        return text
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
#endif
