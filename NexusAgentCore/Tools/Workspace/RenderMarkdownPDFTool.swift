import Foundation
#if canImport(FoundationModels)
import FoundationModels

struct RenderMarkdownPDFTool: Tool {
    let name = AgentToolName.renderMarkdownPDF.rawValue
    let description = "Render Markdown into a PDF file in the active project's workspace."
    let bridge: AppToolBridge

    @Generable
    struct Arguments {
        @Guide(description: "Project-relative PDF output path to write, such as exports/report.pdf")
        var outputPath: String

        @Guide(description: "Optional Markdown content to render directly")
        var markdown: String?

        @Guide(description: "Optional project-relative Markdown file path to render from disk")
        var sourcePath: String?

        @Guide(description: "Whether to overwrite an existing output file. Defaults to true")
        var overwrite: Bool?
    }

    func call(arguments: Arguments) async throws -> String {
        let payload: [String: Any?] = [
            "outputPath": arguments.outputPath,
            "markdown": arguments.markdown,
            "sourcePath": arguments.sourcePath,
            "overwrite": arguments.overwrite ?? true
        ]
        let inputJSON = try? JSONSerialization.data(withJSONObject: payload.compactMapValues { $0 }, options: [.sortedKeys])
        let toolCallID: UUID?
        if let inputJSON {
            toolCallID = try? await bridge.startToolCall(name: name, inputJSON: inputJSON)
        } else {
            toolCallID = nil
        }

        do {
            let result = try await bridge.renderMarkdownPDF(
                .init(
                    markdown: arguments.markdown,
                    sourcePath: arguments.sourcePath,
                    outputPath: arguments.outputPath,
                    overwrite: arguments.overwrite ?? true
                )
            )

            let outputJSON = try await JSONSerialization.data(
                withJSONObject: [
                    "outputPath": result.outputRelativePath,
                    "pageCount": result.pageCount,
                    "attachment": [
                        "path": result.attachment.resolvedPath,
                        "title": result.attachment.displayName
                    ]
                ],
                options: [.sortedKeys]
            )
            if let toolCallID {
                try? await bridge.completeToolCall(
                    id: toolCallID,
                    status: .completed,
                    outputJSON: outputJSON,
                    errorCode: nil,
                    errorText: nil,
                    resultSummary: AppLocalization.format("Rendered PDF to %@", default: "Rendered PDF to %@", result.outputRelativePath)
                )
            }

            return """
            Rendered PDF: \(result.outputRelativePath)
            Pages: \(result.pageCount)
            Attachment ready below the final response.
            """
        } catch {
            let failure = makeAgentToolFailure(
                toolName: .renderMarkdownPDF,
                fallbackReason: AppLocalization.string(
                    "Check that the Markdown source and output path are valid project-relative paths, then try again.",
                    default: "Check that the Markdown source and output path are valid project-relative paths, then try again."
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
}
#endif
