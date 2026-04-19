import Foundation

enum HuggingFaceSourceConfiguration {
    static let storageKey = "debug.huggingface.source.root"
    static let defaultRootString = "https://huggingface.co"
    private static let defaultRootURL = URL(string: defaultRootString)!

    static var currentRootString: String {
        let storedValue = UserDefaults.standard.string(forKey: storageKey) ?? defaultRootString
        return normalizedRootString(storedValue)
    }

    static var currentRootURL: URL {
        resolvedRootURL(from: currentRootString) ?? defaultRootURL
    }

    static func normalizedRootString(_ rawValue: String) -> String {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else {
            return defaultRootString
        }

        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard var components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              let host = components.host,
              host.isEmpty == false else {
            return defaultRootString
        }

        components.scheme = scheme
        components.fragment = nil
        components.query = nil
        let normalized = components.url?.absoluteString ?? defaultRootString
        return normalized.hasSuffix("/") ? String(normalized.dropLast()) : normalized
    }

    static func resolvedRootURL(from rawValue: String) -> URL? {
        URL(string: normalizedRootString(rawValue))
    }

    static func modelsAPIURL() -> URL {
        currentRootURL.appending(path: "api/models")
    }

    static func downloadURL(repositoryID: String, relativePath: String) -> String {
        let repoPath = repositoryID
            .split(separator: "/")
            .map { segment in
                String(segment).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(segment)
            }
            .joined(separator: "/")
        let filePath = relativePath
            .split(separator: "/")
            .map { segment in
                String(segment).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(segment)
            }
            .joined(separator: "/")

        return currentRootURL
            .appending(path: repoPath)
            .appending(path: "resolve")
            .appending(path: "main")
            .appending(path: filePath)
            .appending(queryItems: [URLQueryItem(name: "download", value: "true")])
            .absoluteString
    }
}

struct HuggingFaceGalleryModel: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let repositoryID: String
    let author: String?
    let summary: String
    let pipelineTag: String?
    let downloads: Int
    let likes: Int
    let isGated: Bool
    let lastModified: Date?
    let tags: [String]
    let files: [HuggingFaceGalleryFile]

    var title: String {
        repositoryID.components(separatedBy: "/").last ?? repositoryID
    }

    var subtitle: String {
        if let author, author.isEmpty == false {
            return author
        }
        return repositoryID.components(separatedBy: "/").first ?? repositoryID
    }

    var supportedFiles: [HuggingFaceGalleryFile] {
        files.filter(\.isSupportedForLocalRuntime)
    }

    var sourceLabel: String {
        "Hugging Face"
    }

    var detailsText: String {
        var summaryParts: [String] = []
        if let pipelineTag, pipelineTag.isEmpty == false {
            summaryParts.append(pipelineTag.replacingOccurrences(of: "-", with: " ").capitalized)
        }
        if let license = formattedTagValue(prefix: "License", matching: "license:"), license.isEmpty == false {
            summaryParts.append(license)
        }
        if let baseModel = formattedTagValue(prefix: "Base", matching: "base_model:"), baseModel.isEmpty == false {
            summaryParts.append(baseModel)
        }

        return summaryParts.joined(separator: " • ")
    }

    var estimatedDownloadSizeBytes: Int64? {
        let sizes = supportedFiles.compactMap(\.sizeBytes)
        guard sizes.isEmpty == false else {
            return nil
        }
        return sizes.min()
    }

    var supportedDownloadSizeRange: ClosedRange<Int64>? {
        let sizes = supportedFiles.compactMap(\.sizeBytes)
        guard let minimum = sizes.min(), let maximum = sizes.max() else {
            return nil
        }
        return minimum...maximum
    }

    private func formattedTagValue(prefix: String, matching token: String) -> String? {
        guard let tag = tags.first(where: { $0.hasPrefix(token) }) else {
            return nil
        }
        let value = String(tag.dropFirst(token.count))
        guard value.isEmpty == false else {
            return nil
        }
        return "\(prefix): \(value)"
    }
}

struct HuggingFaceGalleryFile: Identifiable, Hashable, Codable, Sendable {
    let repositoryID: String
    let relativePath: String
    let sizeBytes: Int64?

    var id: String {
        "\(repositoryID)::\(relativePath)"
    }

    var fileName: String {
        URL(fileURLWithPath: relativePath).lastPathComponent
    }

    var displayName: String {
        fileName.replacingOccurrences(of: ".gguf", with: "")
    }

    var quantizationLabel: String? {
        let uppercased = displayName.uppercased()
        let patterns = [
            "Q2_K",
            "Q3_K",
            "Q4_0",
            "Q4_1",
            "Q4_K_S",
            "Q4_K_M",
            "Q4_K_L",
            "Q5_K_S",
            "Q5_K_M",
            "Q5_K_L",
            "Q6_K",
            "Q8_0",
            "IQ2_M",
            "IQ2_XS",
            "IQ2_XXS",
            "IQ3_S",
            "IQ3_M",
            "IQ3_XXS",
            "IQ4_XS",
            "IQ4_NL",
            "F16",
            "BF16"
        ]

        return patterns.first(where: { uppercased.contains($0) })
    }

    var runtimeModelIdentifier: String {
        let repoToken = repositoryID.replacingOccurrences(of: "/", with: "-")
        let fileToken = URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent
        return LocalRuntimeLibraryService.suggestedRuntimeIdentifier(for: "\(repoToken)-\(fileToken)")
    }

    var downloadURL: String {
        HuggingFaceSourceConfiguration.downloadURL(repositoryID: repositoryID, relativePath: relativePath)
    }

    var isSupportedForLocalRuntime: Bool {
        let lowercased = relativePath.lowercased()
        guard lowercased.hasSuffix(".gguf") else {
            return false
        }
        guard lowercased.contains("mmproj") == false else {
            return false
        }
        guard lowercased.range(of: #"-\d{5}-of-\d{5}\.gguf$"#, options: .regularExpression) == nil else {
            return false
        }
        return true
    }
}

enum HuggingFaceModelGalleryService {
    static func searchModels(query: String, limit: Int = 12) async throws -> [HuggingFaceGalleryModel] {
        let boundedLimit = min(max(limit, 1), 100)
        guard var components = URLComponents(
            url: HuggingFaceSourceConfiguration.modelsAPIURL(),
            resolvingAgainstBaseURL: false
        ) else {
            throw LocalRuntimeLibraryError.invalidURL
        }
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var queryItems = [
            URLQueryItem(name: "limit", value: "\(boundedLimit)"),
            URLQueryItem(name: "filter", value: "gguf"),
            URLQueryItem(name: "sort", value: "downloads"),
            URLQueryItem(name: "direction", value: "-1"),
            URLQueryItem(name: "full", value: "true")
        ]
        if trimmedQuery.isEmpty == false {
            queryItems.append(URLQueryItem(name: "search", value: trimmedQuery))
        }
        components.queryItems = queryItems

        guard let url = components.url else {
            throw LocalRuntimeLibraryError.invalidURL
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw LocalRuntimeLibraryError.invalidURL
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let preview = String(decoding: data.prefix(220), as: UTF8.self)
            throw HuggingFaceGalleryError.httpFailure(httpResponse.statusCode, preview)
        }

        let rawItems = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
        return rawItems.compactMap(makeModel(from:))
            .filter { $0.supportedFiles.isEmpty == false || $0.isGated }
    }

    private static func makeModel(from rawItem: [String: Any]) -> HuggingFaceGalleryModel? {
        let repositoryID = (rawItem["modelId"] as? String) ?? (rawItem["id"] as? String) ?? ""
        guard repositoryID.isEmpty == false else {
            return nil
        }

        let tags = rawItem["tags"] as? [String] ?? []
        let rawSiblings: [[String: Any]] = rawItem["siblings"] as? [[String: Any]] ?? []
        let files: [HuggingFaceGalleryFile] = rawSiblings
            .compactMap { sibling -> HuggingFaceGalleryFile? in
                guard let relativePath = sibling["rfilename"] as? String else {
                    return nil
                }
                let size: Int64?
                if let rawSize = sibling["size"] as? NSNumber {
                    size = rawSize.int64Value
                } else if let rawSize = sibling["size"] as? Int64 {
                    size = rawSize
                } else if let rawSize = sibling["size"] as? Int {
                    size = Int64(rawSize)
                } else {
                    size = nil
                }
                return HuggingFaceGalleryFile(repositoryID: repositoryID, relativePath: relativePath, sizeBytes: size)
            }
            .sorted { (left: HuggingFaceGalleryFile, right: HuggingFaceGalleryFile) in
                left.fileName.localizedCaseInsensitiveCompare(right.fileName) == .orderedAscending
            }

        let summaryParts = [
            rawItem["pipeline_tag"] as? String,
            tags.first(where: { $0.hasPrefix("license:") })?.replacingOccurrences(of: "license:", with: ""),
            tags.contains("conversational") ? "chat-ready" : nil
        ]
        .compactMap { $0 }

        let lastModified = (rawItem["lastModified"] as? String).flatMap(iso8601Formatter.date(from:))
        let likes = rawItem["likes"] as? Int ?? 0
        let downloads = rawItem["downloads"] as? Int ?? 0

        return HuggingFaceGalleryModel(
            id: repositoryID,
            repositoryID: repositoryID,
            author: rawItem["author"] as? String,
            summary: summaryParts.isEmpty ? repositoryID : summaryParts.joined(separator: " • "),
            pipelineTag: rawItem["pipeline_tag"] as? String,
            downloads: downloads,
            likes: likes,
            isGated: rawItem["gated"] as? Bool ?? false,
            lastModified: lastModified,
            tags: tags,
            files: files
        )
    }

    private static let iso8601Formatter = ISO8601DateFormatter()
}

enum HuggingFaceGalleryError: LocalizedError {
    case httpFailure(Int, String)

    var errorDescription: String? {
        switch self {
        case .httpFailure(let statusCode, let preview):
            let trimmedPreview = preview.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedPreview.isEmpty {
                return "Hugging Face returned HTTP \(statusCode)."
            }
            return "Hugging Face returned HTTP \(statusCode): \(trimmedPreview)"
        }
    }
}
