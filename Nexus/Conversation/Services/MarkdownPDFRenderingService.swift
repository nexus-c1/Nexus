import CoreGraphics
import CoreText
import Foundation
import Markdown
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

private enum MarkdownPDFAttributedRenderer {
    static func render(
        document: Document,
        baseURL: URL?,
        settings: MarkdownPDFExportSettings
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let blocks = Array(document.children)

        for (index, block) in blocks.enumerated() {
            result.append(blockAttributedString(from: block, baseURL: baseURL, settings: settings, listDepth: 0))
            if index < blocks.count - 1 {
                result.append(blockSpacer(height: settings.paragraphSpacing))
            }
        }

        if result.length == 0 {
            result.append(NSAttributedString(string: " ", attributes: baseAttributes(font: platformSystemFont(size: settings.baseFontSize), settings: settings)))
        }

        return result
    }

    private static func blockAttributedString(
        from markup: any Markup,
        baseURL: URL?,
        settings: MarkdownPDFExportSettings,
        listDepth: Int
    ) -> NSAttributedString {
        if let heading = markup as? Heading {
            let fontSize: CGFloat = switch heading.level {
            case 1: settings.baseFontSize * 2.0
            case 2: settings.baseFontSize * 1.64
            case 3: settings.baseFontSize * 1.34
            default: settings.baseFontSize * 1.12
            }

            let content = NSMutableAttributedString()
            content.append(blockSpacer(height: heading.level <= 2 ? settings.paragraphSpacing * 0.85 : settings.paragraphSpacing * 0.45))
            content.append(inlineAttributedString(from: heading, settings: settings, font: platformBoldFont(size: fontSize)))
            return content
        }

        if let paragraph = markup as? Paragraph {
            if let image = MarkdownImageResolver.standaloneImage(from: paragraph) {
                let altText = markdownImageAltText(for: image)
                return NSAttributedString(
                    string: "[Image: \(altText)]",
                    attributes: baseAttributes(font: platformItalicFont(size: settings.baseFontSize), settings: settings)
                )
            }
            return inlineAttributedString(from: paragraph, settings: settings, font: platformSystemFont(size: settings.baseFontSize))
        }

        if let codeBlock = markup as? CodeBlock {
            return NSAttributedString(
                string: codeBlock.code,
                attributes: codeBlockAttributes(settings: settings)
            )
        }

        if markup is ThematicBreak {
            return NSAttributedString(
                string: "────────────────────────",
                attributes: [
                    .font: platformSystemFont(size: settings.baseFontSize * 0.9),
                    .foregroundColor: platformGrayColor
                ]
            )
        }

        if let blockQuote = markup as? BlockQuote {
            let content = NSMutableAttributedString(
                string: "▌ ",
                attributes: [
                    .font: platformBoldFont(size: settings.baseFontSize),
                    .foregroundColor: platformGrayColor
                ]
            )
            for (index, child) in Array(blockQuote.children).enumerated() {
                if index > 0 {
                    content.append(NSAttributedString(string: "\n"))
                }
                content.append(blockAttributedString(from: child, baseURL: baseURL, settings: settings, listDepth: listDepth))
            }
            return content
        }

        if let unorderedList = markup as? UnorderedList {
            return listAttributedString(
                items: Array(unorderedList.children),
                ordered: false,
                settings: settings,
                listDepth: listDepth,
                baseURL: baseURL
            )
        }

        if let orderedList = markup as? OrderedList {
            return listAttributedString(
                items: Array(orderedList.children),
                ordered: true,
                settings: settings,
                listDepth: listDepth,
                baseURL: baseURL
            )
        }

        let content = NSMutableAttributedString()
        for (index, child) in Array(markup.children).enumerated() {
            if index > 0 {
                content.append(NSAttributedString(string: "\n"))
            }
            content.append(blockAttributedString(from: child, baseURL: baseURL, settings: settings, listDepth: listDepth))
        }
        return content
    }

    private static func listAttributedString(
        items: [any Markup],
        ordered: Bool,
        settings: MarkdownPDFExportSettings,
        listDepth: Int,
        baseURL: URL?
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let indent = String(repeating: "    ", count: listDepth)

        for (index, item) in items.enumerated() {
            if index > 0 {
                result.append(NSAttributedString(string: "\n"))
            }

            let prefix = ordered ? "\(index + 1)." : "•"
            result.append(
                NSAttributedString(
                    string: "\(indent)\(prefix) ",
                    attributes: baseAttributes(font: platformBoldFont(size: settings.baseFontSize), settings: settings)
                )
            )

            let children = Array(item.children)
            for (childIndex, child) in children.enumerated() {
                if childIndex > 0 {
                    result.append(NSAttributedString(string: "\n"))
                    result.append(NSAttributedString(string: indent + "   "))
                }
                result.append(blockAttributedString(from: child, baseURL: baseURL, settings: settings, listDepth: listDepth + 1))
            }
        }

        return result
    }

    private static func inlineAttributedString(
        from markup: any Markup,
        settings: MarkdownPDFExportSettings,
        font: PlatformFont
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()

        for child in markup.children {
            result.append(inlineNode(from: child, settings: settings, inheritedFont: font))
        }

        if result.length == 0, let text = markup as? Markdown.Text {
            return NSAttributedString(
                string: text.string,
                attributes: baseAttributes(font: font, settings: settings)
            )
        }

        return result
    }

    private static func inlineNode(
        from markup: any Markup,
        settings: MarkdownPDFExportSettings,
        inheritedFont: PlatformFont
    ) -> NSAttributedString {
        switch markup {
        case let text as Markdown.Text:
            return NSAttributedString(
                string: text.string,
                attributes: baseAttributes(font: inheritedFont, settings: settings)
            )
        case _ as SoftBreak:
            return NSAttributedString(
                string: " ",
                attributes: baseAttributes(font: inheritedFont, settings: settings)
            )
        case _ as LineBreak:
            return NSAttributedString(
                string: "\n",
                attributes: baseAttributes(font: inheritedFont, settings: settings)
            )
        case let emphasis as Emphasis:
            return inlineAttributedString(from: emphasis, settings: settings, font: platformItalicFont(size: inheritedFont.pointSize))
        case let strong as Strong:
            return inlineAttributedString(from: strong, settings: settings, font: platformBoldFont(size: inheritedFont.pointSize))
        case let inlineCode as InlineCode:
            return NSAttributedString(
                string: inlineCode.code,
                attributes: baseAttributes(font: platformMonospacedFont(size: max(inheritedFont.pointSize * 0.94, 8)), settings: settings)
            )
        case let link as Markdown.Link:
            let attributed = NSMutableAttributedString(
                attributedString: inlineAttributedString(from: link, settings: settings, font: inheritedFont)
            )
            attributed.addAttributes([
                .foregroundColor: platformLinkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ], range: NSRange(location: 0, length: attributed.length))
            return attributed
        case let image as Markdown.Image:
            return NSAttributedString(
                string: "[Image: \(markdownImageAltText(for: image))]",
                attributes: baseAttributes(font: platformItalicFont(size: inheritedFont.pointSize), settings: settings)
            )
        default:
            return inlineAttributedString(from: markup, settings: settings, font: inheritedFont)
        }
    }

    private static func baseAttributes(
        font: PlatformFont,
        settings: MarkdownPDFExportSettings
    ) -> [NSAttributedString.Key: Any] {
        [
            .font: font,
            .foregroundColor: platformTextColor,
            .paragraphStyle: paragraphStyle(for: font, settings: settings)
        ]
    }

    private static func codeBlockAttributes(settings: MarkdownPDFExportSettings) -> [NSAttributedString.Key: Any] {
        let font = platformMonospacedFont(size: settings.codeBlockFontSize)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = max(font.pointSize * (settings.lineHeightMultiple - 1), 0)
        style.paragraphSpacing = settings.paragraphSpacing
        style.firstLineHeadIndent = 12
        style.headIndent = 12
        style.tailIndent = -12
        return [
            .font: font,
            .foregroundColor: platformTextColor,
            .paragraphStyle: style
        ]
    }

    private static func paragraphStyle(
        for font: PlatformFont,
        settings: MarkdownPDFExportSettings
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = max(font.pointSize * (settings.lineHeightMultiple - 1), 0)
        style.paragraphSpacing = settings.paragraphSpacing
        return style
    }

    private static func blockSpacer(height: CGFloat) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = max(height, 0)
        style.maximumLineHeight = max(height, 0)
        return NSAttributedString(string: "\n", attributes: [.paragraphStyle: style])
    }

    private static func markdownImageAltText(for image: Markdown.Image) -> String {
        let value = Array(image.children).reduce(into: "") { partialResult, child in
            if let text = child as? Markdown.Text {
                partialResult.append(text.string)
            } else {
                partialResult.append(Array(child.children).compactMap { ($0 as? Markdown.Text)?.string }.joined())
            }
        }
        return value.isEmpty ? "image" : value
    }
}

private enum MarkdownNativePDFRenderer {
    static func renderPDF(
        document: Document,
        baseURL: URL?,
        settings: MarkdownPDFExportSettings
    ) throws -> (Data, Int) {
        let attributed = MarkdownPDFAttributedRenderer.render(
            document: document,
            baseURL: baseURL,
            settings: settings
        )
        let framesetter = CTFramesetterCreateWithAttributedString(attributed as CFAttributedString)
        let output = NSMutableData()
        guard let consumer = CGDataConsumer(data: output as CFMutableData) else {
            throw MarkdownPDFRenderError.pdfEncodingFailed
        }

        var mediaBox = CGRect(origin: .zero, size: settings.pageSize)
        guard let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw MarkdownPDFRenderError.pdfEncodingFailed
        }

        let contentRect = CGRect(
            x: settings.leftMargin,
            y: settings.bottomMargin,
            width: settings.contentSize.width,
            height: settings.contentSize.height
        )

        var currentRange = CFRange(location: 0, length: 0)
        var pageIndex = 0
        repeat {
            context.beginPDFPage(nil)
            context.textMatrix = .identity
            context.saveGState()
            context.setFillColor(platformPageBackgroundColor.cgColor)
            context.fill(mediaBox)
            context.restoreGState()

            let path = CGMutablePath()
            path.addRect(contentRect)
            let frame = CTFramesetterCreateFrame(framesetter, currentRange, path, nil)
            CTFrameDraw(frame, context)

            pageIndex += 1
            context.endPDFPage()

            let visibleRange = CTFrameGetVisibleStringRange(frame)
            guard visibleRange.length > 0 else {
                break
            }
            currentRange.location += visibleRange.length
        } while currentRange.location < attributed.length

        context.closePDF()
        guard output.length > 0 else {
            throw MarkdownPDFRenderError.pdfEncodingFailed
        }

        let finalData = try MarkdownPDFRenderService.decoratePDF(output as Data, settings: settings)
        return (finalData, max(pageIndex, 1))
    }
}

@MainActor
enum MarkdownPDFRenderService {
    static func render(
        request: MarkdownPDFRenderRequest,
        workspaceURL: URL,
        settings: MarkdownPDFExportSettings
    ) async throws -> MarkdownPDFRenderResult {
        let sourcePath = request.sourcePath?.trimmingCharacters(in: .whitespacesAndNewlines)
        let inlineMarkdown = request.markdown?.trimmingCharacters(in: .whitespacesAndNewlines)
        let usesInlineMarkdown = inlineMarkdown?.isEmpty == false
        let usesSourceFile = sourcePath?.isEmpty == false

        if usesInlineMarkdown && usesSourceFile {
            throw MarkdownPDFRenderError.conflictingMarkdownSource
        }
        guard usesInlineMarkdown || usesSourceFile else {
            throw MarkdownPDFRenderError.missingMarkdownSource
        }

        let outputURL = try resolvedProjectURL(for: request.outputPath, workspaceURL: workspaceURL)
        if FileManager.default.fileExists(atPath: outputURL.path(percentEncoded: false)), request.overwrite == false {
            throw MarkdownPDFRenderError.outputAlreadyExists(request.outputPath)
        }

        let sourceMarkdown: String
        let baseURL: URL?
        if let sourcePath, sourcePath.isEmpty == false {
            let sourceURL = try resolvedProjectURL(for: sourcePath, workspaceURL: workspaceURL)
            guard FileManager.default.fileExists(atPath: sourceURL.path(percentEncoded: false)) else {
                throw MarkdownPDFRenderError.missingSourceFile(sourcePath)
            }
            sourceMarkdown = try String(contentsOf: sourceURL, encoding: .utf8)
            baseURL = sourceURL.deletingLastPathComponent()
        } else {
            sourceMarkdown = inlineMarkdown ?? ""
            baseURL = nil
        }

        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let document = Document(parsing: sourceMarkdown)
        let (pdfData, pageCount) = try await renderPDFData(
            document: document,
            baseURL: baseURL,
            settings: settings
        )
        try pdfData.write(to: outputURL, options: .atomic)

        let relativePath = relativePathIfContained(outputURL, workspaceURL: workspaceURL) ?? request.outputPath
        return MarkdownPDFRenderResult(
            outputURL: outputURL,
            outputRelativePath: relativePath,
            pageCount: pageCount
        )
    }

    private static func resolvedProjectURL(for relativePath: String, workspaceURL: URL) throws -> URL {
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false, trimmed.hasPrefix("/") == false else {
            throw MarkdownPDFRenderError.invalidProjectPath
        }

        let candidate = workspaceURL
            .appending(path: trimmed, directoryHint: .notDirectory)
            .standardizedFileURL
        guard candidate.path(percentEncoded: false).hasPrefix(workspaceURL.standardizedFileURL.path(percentEncoded: false)) else {
            throw MarkdownPDFRenderError.invalidProjectPath
        }
        return candidate
    }

    private static func relativePathIfContained(_ url: URL, workspaceURL: URL) -> String? {
        let root = workspaceURL.standardizedFileURL
        let candidate = url.standardizedFileURL
        let rootComponents = root.pathComponents
        let candidateComponents = candidate.pathComponents
        guard candidateComponents.starts(with: rootComponents) else {
            return nil
        }
        let relativeComponents = candidateComponents.dropFirst(rootComponents.count)
        guard relativeComponents.isEmpty == false else {
            return nil
        }
        return NSString.path(withComponents: Array(relativeComponents))
    }

    private static func renderPDFData(
        document: Document,
        baseURL: URL?,
        settings: MarkdownPDFExportSettings
    ) async throws -> (Data, Int) {
        try MarkdownNativePDFRenderer.renderPDF(
            document: document,
            baseURL: baseURL,
            settings: settings
        )
    }

    static func decoratePDF(
        _ pdfData: Data,
        settings: MarkdownPDFExportSettings
    ) throws -> Data {
        guard let provider = CGDataProvider(data: pdfData as CFData),
              let source = CGPDFDocument(provider) else {
            throw MarkdownPDFRenderError.pdfEncodingFailed
        }

        let output = NSMutableData()
        guard let consumer = CGDataConsumer(data: output as CFMutableData) else {
            throw MarkdownPDFRenderError.pdfEncodingFailed
        }

        var defaultMediaBox = CGRect(origin: .zero, size: settings.pageSize)
        guard let context = CGContext(consumer: consumer, mediaBox: &defaultMediaBox, nil) else {
            throw MarkdownPDFRenderError.pdfEncodingFailed
        }

        let pageCount = max(source.numberOfPages, 1)
        for pageIndex in 1...pageCount {
            guard let page = source.page(at: pageIndex) else {
                continue
            }

            var mediaBox = page.getBoxRect(.mediaBox)
            if mediaBox.isEmpty {
                mediaBox = CGRect(origin: .zero, size: settings.pageSize)
            }

            context.beginPDFPage(nil)
            context.drawPDFPage(page)

            if settings.pageNumberEnabled {
                drawPageNumber(
                    in: context,
                    pageIndex: pageIndex - 1,
                    totalPages: pageCount,
                    pageRect: mediaBox,
                    settings: settings
                )
            }

            context.endPDFPage()
        }

        context.closePDF()
        guard output.length > 0 else {
            throw MarkdownPDFRenderError.pdfEncodingFailed
        }
        return output as Data
    }

    static func drawPageNumber(
        in context: CGContext,
        pageIndex: Int,
        totalPages: Int,
        pageRect: CGRect,
        settings: MarkdownPDFExportSettings
    ) {
        let text = totalPages > 0 ? "\(pageIndex + 1) / \(totalPages)" : "\(pageIndex + 1)"
        let attributes: [NSAttributedString.Key: Any] = [
            .font: platformSystemFont(size: settings.pageNumberFontSize),
            .foregroundColor: platformGrayColor
        ]
        let attributed = NSAttributedString(string: text, attributes: attributes)
        let line = CTLineCreateWithAttributedString(attributed as CFAttributedString)
        let bounds = CTLineGetBoundsWithOptions(line, [.useOpticalBounds])
        let x = (pageRect.midX - (bounds.width / 2)) + settings.pageNumberHorizontalOffset
        let y = max(18, settings.bottomMargin * 0.42 + settings.pageNumberVerticalOffset)

        context.saveGState()
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, context)
        context.restoreGState()
    }

}

#if os(macOS)
private typealias PlatformFont = NSFont

private func platformSystemFont(size: CGFloat) -> NSFont {
    NSFont.systemFont(ofSize: size)
}

private func platformBoldFont(size: CGFloat) -> NSFont {
    NSFont.systemFont(ofSize: size, weight: .semibold)
}

private func platformItalicFont(size: CGFloat) -> NSFont {
    NSFontManager.shared.convert(NSFont.systemFont(ofSize: size), toHaveTrait: .italicFontMask)
}

private func platformMonospacedFont(size: CGFloat) -> NSFont {
    NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
}

private let platformGrayColor = NSColor(calibratedWhite: 0.35, alpha: 1)
private let platformTextColor = NSColor(calibratedWhite: 0.08, alpha: 1)
private let platformLinkColor = NSColor.systemBlue
private let platformPageBackgroundColor = NSColor.white
#elseif os(iOS)
private typealias PlatformFont = UIFont

private func platformSystemFont(size: CGFloat) -> UIFont {
    UIFont.systemFont(ofSize: size)
}

private func platformBoldFont(size: CGFloat) -> UIFont {
    UIFont.systemFont(ofSize: size, weight: .semibold)
}

private func platformItalicFont(size: CGFloat) -> UIFont {
    UIFont.italicSystemFont(ofSize: size)
}

private func platformMonospacedFont(size: CGFloat) -> UIFont {
    UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
}

private let platformGrayColor = UIColor(white: 0.35, alpha: 1)
private let platformTextColor = UIColor(white: 0.08, alpha: 1)
private let platformLinkColor = UIColor.systemBlue
private let platformPageBackgroundColor = UIColor.white
#endif

enum MarkdownImageResolver {
    static func standaloneImage(from paragraph: Paragraph) -> Markdown.Image? {
        let content = Array(paragraph.children)
        guard content.count == 1 else {
            return nil
        }
        return content.first as? Markdown.Image
    }

}
