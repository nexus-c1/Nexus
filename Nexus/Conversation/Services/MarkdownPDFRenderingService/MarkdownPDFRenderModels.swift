import CoreGraphics
import Foundation
import UniformTypeIdentifiers

struct MarkdownPDFRenderRequest: Sendable {
    let markdown: String?
    let sourcePath: String?
    let outputPath: String
    let overwrite: Bool
}

struct MarkdownPDFRenderResult: Sendable {
    let outputURL: URL
    let outputRelativePath: String
    let pageCount: Int

    var attachment: ConversationAttachment {
        let fileSize = (try? outputURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
        return ConversationAttachment(
            displayName: outputURL.lastPathComponent,
            resolvedPath: outputURL.path(percentEncoded: false),
            projectRelativePath: outputRelativePath,
            fileSizeBytes: fileSize,
            contentType: UTType.pdf.identifier
        )
    }
}

enum MarkdownPDFPaperSize: String, CaseIterable, Sendable {
    case a4
    case a3
    case b4
    case usLetter = "us_letter"
    case usLegal = "us_legal"
    case usTabloid = "us_tabloid"

    var displayName: String {
        switch self {
        case .a4:
            "A4"
        case .a3:
            "A3"
        case .b4:
            "B4"
        case .usLetter:
            "US Letter"
        case .usLegal:
            "US Legal"
        case .usTabloid:
            "US Tabloid"
        }
    }

    var pageSize: CGSize {
        switch self {
        case .a4:
            CGSize(width: 595.28, height: 841.89)
        case .a3:
            CGSize(width: 841.89, height: 1190.55)
        case .b4:
            CGSize(width: 708.66, height: 1000.63)
        case .usLetter:
            CGSize(width: 612, height: 792)
        case .usLegal:
            CGSize(width: 612, height: 1008)
        case .usTabloid:
            CGSize(width: 792, height: 1224)
        }
    }
}

struct MarkdownPDFExportSettings: Sendable {
    let paperSize: MarkdownPDFPaperSize
    let topMargin: CGFloat
    let leftMargin: CGFloat
    let rightMargin: CGFloat
    let bottomMargin: CGFloat
    let baseFontSize: CGFloat
    let pageNumberEnabled: Bool
    let pageNumberFontSize: CGFloat
    let pageNumberHorizontalOffset: CGFloat
    let pageNumberVerticalOffset: CGFloat
    let pageBorderEnabled: Bool
    let pageBorderWidth: CGFloat
    let pageBorderInset: CGFloat
    let lineHeightMultiple: CGFloat
    let paragraphSpacing: CGFloat
    let codeBlockFontSize: CGFloat

    var pageSize: CGSize { paperSize.pageSize }
    var contentSize: CGSize {
        CGSize(
            width: max(pageSize.width - leftMargin - rightMargin, 120),
            height: max(pageSize.height - topMargin - bottomMargin, 120)
        )
    }

    var pageBorderRect: CGRect {
        let inset = max(pageBorderInset, 0)
        return CGRect(
            x: inset,
            y: inset,
            width: max(pageSize.width - inset * 2, 1),
            height: max(pageSize.height - inset * 2, 1)
        )
    }
}

enum MarkdownPDFRenderError: LocalizedError {
    case missingMarkdownSource
    case conflictingMarkdownSource
    case invalidProjectPath
    case missingSourceFile(String)
    case outputAlreadyExists(String)
    case pdfEncodingFailed

    var errorDescription: String? {
        switch self {
        case .missingMarkdownSource:
            return AppLocalization.string("Provide either markdown text or a project-relative Markdown file path.", default: "Provide either markdown text or a project-relative Markdown file path.")
        case .conflictingMarkdownSource:
            return AppLocalization.string("Provide either markdown text or a project-relative Markdown file path, not both.", default: "Provide either markdown text or a project-relative Markdown file path, not both.")
        case .invalidProjectPath:
            return AppLocalization.string("The Markdown PDF tool only accepts project-relative paths inside the active project folder.", default: "The Markdown PDF tool only accepts project-relative paths inside the active project folder.")
        case .missingSourceFile(let path):
            return AppLocalization.format("Markdown source file not found: %@", default: "Markdown source file not found: %@", path)
        case .outputAlreadyExists(let path):
            return AppLocalization.format("A file already exists at %@.", default: "A file already exists at %@.", path)
        case .pdfEncodingFailed:
            return AppLocalization.string("The Markdown PDF could not be encoded.", default: "The Markdown PDF could not be encoded.")
        }
    }
}

enum MarkdownPDFExportSettingsResolver {
    static func resolve(from settings: ModelServiceSettings?) -> MarkdownPDFExportSettings {
        let paperSize = settings?.markdownPDFPaperSizeRawValue
            .flatMap(MarkdownPDFPaperSize.init(rawValue:))
            ?? .a4
        return MarkdownPDFExportSettings(
            paperSize: paperSize,
            topMargin: CGFloat(max(settings?.markdownPDFTopMarginPoints ?? 56, 12)),
            leftMargin: CGFloat(max(settings?.markdownPDFLeftMarginPoints ?? 52, 12)),
            rightMargin: CGFloat(max(settings?.markdownPDFRightMarginPoints ?? 52, 12)),
            bottomMargin: CGFloat(max(settings?.markdownPDFBottomMarginPoints ?? 64, 12)),
            baseFontSize: CGFloat(max(settings?.markdownPDFBaseFontSizePoints ?? 14, 10)),
            pageNumberEnabled: settings?.markdownPDFPageNumberEnabled ?? true,
            pageNumberFontSize: CGFloat(max(settings?.markdownPDFPageNumberFontSizePoints ?? 11, 8)),
            pageNumberHorizontalOffset: CGFloat(settings?.markdownPDFPageNumberHorizontalOffsetPoints ?? 0),
            pageNumberVerticalOffset: CGFloat(settings?.markdownPDFPageNumberVerticalOffsetPoints ?? 0),
            pageBorderEnabled: settings?.markdownPDFPageBorderEnabled ?? true,
            pageBorderWidth: CGFloat(max(settings?.markdownPDFPageBorderWidthPoints ?? 1, 0)),
            pageBorderInset: CGFloat(max(settings?.markdownPDFPageBorderInsetPoints ?? 18, 0)),
            lineHeightMultiple: CGFloat(max(settings?.markdownPDFLineHeightPercent ?? 145, 110)) / 100,
            paragraphSpacing: CGFloat(max(settings?.markdownPDFParagraphSpacingPoints ?? 10, 0)),
            codeBlockFontSize: CGFloat(max(settings?.markdownPDFCodeBlockFontSizePoints ?? 13, 8))
        )
    }
}
