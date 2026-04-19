import Foundation

extension LocalConversationEngine {
    func executeProjectFileToolCall(
        _ toolName: AgentToolName,
        arguments dictionary: [String: Any],
        bridge: AppToolBridge
    ) async throws -> String {
        switch toolName {
        case .renderMarkdownPDF:
            return try await RenderMarkdownPDFTool(bridge: bridge).call(
                arguments: .init(
                    outputPath: dictionary["outputPath"] as? String ?? dictionary["output_path"] as? String ?? "",
                    markdown: dictionary["markdown"] as? String,
                    sourcePath: dictionary["sourcePath"] as? String ?? dictionary["source_path"] as? String,
                    overwrite: dictionary["overwrite"] as? Bool ?? true
                )
            )
        case .listDirectory:
            return try await ListDirectoryTool(bridge: bridge).call(
                arguments: .init(
                    path: dictionary["path"] as? String
                )
            )
        case .findFiles:
            return try await FindFilesTool(bridge: bridge).call(
                arguments: .init(
                    pattern: dictionary["pattern"] as? String ?? "",
                    path: dictionary["path"] as? String
                )
            )
        case .findTextInFiles:
            return try await FindTextInFilesTool(bridge: bridge).call(
                arguments: .init(
                    query: dictionary["query"] as? String ?? "",
                    path: dictionary["path"] as? String,
                    limit: dictionary["limit"] as? Int ?? bridge.toolConfiguration.projectFileSearchDefaultResultLimit
                )
            )
        case .readFile:
            return try await ReadProjectFileTool(bridge: bridge).call(
                arguments: .init(
                    path: dictionary["path"] as? String ?? "",
                    offset: dictionary["offset"] as? Int,
                    limit: dictionary["limit"] as? Int ?? bridge.toolConfiguration.projectFileReadDefaultLineLimit
                )
            )
        case .createFolder:
            return try await CreateFolderTool(bridge: bridge).call(
                arguments: .init(
                    path: dictionary["path"] as? String ?? ""
                )
            )
        case .createFile:
            return try await CreateProjectFileTool(bridge: bridge).call(
                arguments: .init(
                    path: dictionary["path"] as? String ?? "",
                    content: dictionary["content"] as? String ?? ""
                )
            )
        case .editFile:
            return try await EditProjectFileTool(bridge: bridge).call(
                arguments: .init(
                    path: dictionary["path"] as? String ?? "",
                    content: dictionary["content"] as? String ?? ""
                )
            )
        case .replaceString:
            return try await ReplaceStringTool(bridge: bridge).call(
                arguments: .init(
                    path: dictionary["path"] as? String ?? "",
                    oldString: dictionary["oldString"] as? String ?? dictionary["old_string"] as? String ?? "",
                    newString: dictionary["newString"] as? String ?? dictionary["new_string"] as? String ?? "",
                    replaceAll: dictionary["replaceAll"] as? Bool ?? dictionary["replace_all"] as? Bool
                )
            )
        case .applyPatch:
            return try await ApplyPatchTool(bridge: bridge).call(
                arguments: .init(
                    path: dictionary["path"] as? String ?? "",
                    patch: dictionary["patch"] as? String ?? ""
                )
            )
        default:
            throw ModelServiceError.httpFailure(0, "Unsupported project file tool: \(toolName.rawValue)")
        }
    }
}
