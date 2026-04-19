import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct SharedExportFile: Identifiable {
    let id = UUID()
    let suggestedName: String
    let url: URL?
#if os(macOS)
    let image: NSImage?
#elseif os(iOS)
    let image: UIImage?
#endif
}

enum ConversationExportError: LocalizedError {
    case renderFailed
    case pngEncodingFailed
    case pdfEncodingFailed

    var errorDescription: String? {
        switch self {
        case .renderFailed:
            AppLocalization.string("The conversation export could not be rendered.", default: "The conversation export could not be rendered.")
        case .pngEncodingFailed:
            AppLocalization.string("The conversation image could not be encoded.", default: "The conversation image could not be encoded.")
        case .pdfEncodingFailed:
            AppLocalization.string("The conversation PDF could not be encoded.", default: "The conversation PDF could not be encoded.")
        }
    }
}

@MainActor
enum ConversationExportRenderer {
    nonisolated static let canvasWidth: CGFloat = 1080
    private static let filePrefix = "nexus-conversation-export"

    static func renderConversationImage(
        conversationTitle: String,
        branchName: String?,
        turns: [ProjectedTurn]
    ) throws -> SharedExportFile {
        try renderImage(
            filePrefix: conversationTitle,
            content: ConversationExportSheet(
                title: conversationTitle,
                subtitle: branchName,
                turns: turns
            )
        )
    }

    static func renderTurnImage(
        conversationTitle: String,
        turnTitle: String,
        turn: ProjectedTurn
    ) throws -> SharedExportFile {
        try renderImage(
            filePrefix: "\(conversationTitle)-\(turnTitle)",
            content: ConversationExportSheet(
                title: conversationTitle,
                subtitle: turnTitle,
                turns: [turn]
            )
        )
    }

    static func renderConversationPDF(
        conversationTitle: String,
        branchName: String?,
        turns: [ProjectedTurn],
        canvasWidth: CGFloat = ConversationExportRenderer.canvasWidth
    ) throws -> SharedExportFile {
        try renderPDF(
            filePrefix: conversationTitle,
            canvasWidth: canvasWidth,
            content: ConversationExportSheet(
                title: conversationTitle,
                subtitle: branchName,
                turns: turns
            )
        )
    }

    static func renderTurnPDF(
        conversationTitle: String,
        turnTitle: String,
        turn: ProjectedTurn,
        canvasWidth: CGFloat = ConversationExportRenderer.canvasWidth
    ) throws -> SharedExportFile {
        try renderPDF(
            filePrefix: "\(conversationTitle)-\(turnTitle)",
            canvasWidth: canvasWidth,
            content: ConversationExportSheet(
                title: conversationTitle,
                subtitle: turnTitle,
                turns: [turn]
            )
        )
    }

    static func makeConversationPDFData(
        conversationTitle: String,
        branchName: String?,
        turns: [ProjectedTurn],
        canvasWidth: CGFloat
    ) throws -> Data {
        try renderPDFData(
            canvasWidth: canvasWidth,
            content: ConversationExportSheet(
                title: conversationTitle,
                subtitle: branchName,
                turns: turns
            )
        )
    }

    private static func renderImage<Content: View>(
        filePrefix: String,
        content: Content
    ) throws -> SharedExportFile {
        cleanupExpiredExports()

        let view = content
            .frame(width: canvasWidth, alignment: .topLeading)
            .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(width: canvasWidth, height: nil)
        renderer.scale = renderScale

#if os(macOS)
        guard let cgImage = renderer.cgImage else {
            throw ConversationExportError.renderFailed
        }
        let opaque = Self.strippingAlpha(from: cgImage)
        let image = NSImage(
            cgImage: opaque,
            size: NSSize(width: opaque.width, height: opaque.height)
        )
        let bitmap = NSBitmapImageRep(cgImage: opaque)
        guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
            throw ConversationExportError.pngEncodingFailed
        }
        let url = FileManager.default.temporaryDirectory
            .appending(path: uniqueFileName(filePrefix))
            .appendingPathExtension("png")
        try pngData.write(to: url, options: .atomic)
        return SharedExportFile(
            suggestedName: sanitizedFileName(filePrefix),
            url: url,
            image: image
        )
#elseif os(iOS)
        guard let cgImage = renderer.cgImage else {
            throw ConversationExportError.renderFailed
        }
        let opaque = Self.strippingAlpha(from: cgImage)
        let image = UIImage(cgImage: opaque, scale: renderScale, orientation: .up)
        return SharedExportFile(
            suggestedName: sanitizedFileName(filePrefix),
            url: nil,
            image: image
        )
#endif
    }

    private static func renderPDF<Content: View>(
        filePrefix: String,
        canvasWidth: CGFloat,
        content: Content
    ) throws -> SharedExportFile {
        cleanupExpiredExports()

        let pdfData = try renderPDFData(
            canvasWidth: canvasWidth,
            content: content
        )
        let url = FileManager.default.temporaryDirectory
            .appending(path: uniqueFileName(filePrefix))
            .appendingPathExtension("pdf")
        try pdfData.write(to: url, options: .atomic)

        return SharedExportFile(
            suggestedName: sanitizedFileName(filePrefix),
            url: url,
            image: nil
        )
    }

    private static func renderPDFData<Content: View>(
        canvasWidth: CGFloat,
        content: Content
    ) throws -> Data {
        let view = content
            .frame(width: canvasWidth, alignment: .topLeading)
            .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(width: canvasWidth, height: nil)

        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else {
            throw ConversationExportError.pdfEncodingFailed
        }

        var renderError: Error?
        renderer.render { size, renderInContext in
            let pageHeight = max(size.height, 1)
            var mediaBox = CGRect(origin: .zero, size: CGSize(width: canvasWidth, height: pageHeight))
            guard let pdfContext = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
                renderError = ConversationExportError.pdfEncodingFailed
                return
            }

            pdfContext.beginPDFPage(nil)
            renderInContext(pdfContext)
            pdfContext.endPDFPage()
            pdfContext.closePDF()
        }

        if let renderError {
            throw renderError
        }
        guard data.length > 0 else {
            throw ConversationExportError.pdfEncodingFailed
        }
        return data as Data
    }

    private static func strippingAlpha(from source: CGImage) -> CGImage {
        let colorSpace = source.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: source.width,
            height: source.height,
            bitsPerComponent: source.bitsPerComponent,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            return source
        }
        context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        return context.makeImage() ?? source
    }

    private static var renderScale: CGFloat {
#if os(macOS)
        NSScreen.main?.backingScaleFactor ?? 2
#else
        let scale = UITraitCollection.current.displayScale
        return scale > 0 ? scale : 2
#endif
    }

    private static func sanitizedFileName(_ rawValue: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(.whitespaces).union(CharacterSet(charactersIn: "-_"))
        let cleanedScalars = rawValue.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let cleaned = String(cleanedScalars)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "-")
        return cleaned.isEmpty ? "conversation-export" : cleaned
    }

    private static func uniqueFileName(_ rawValue: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let timestamp = formatter.string(from: .now)
        return "\(filePrefix)-\(sanitizedFileName(rawValue))-\(timestamp)-\(UUID().uuidString)"
    }

    private static func cleanupExpiredExports() {
        let fileManager = FileManager.default
        let rootURL = fileManager.temporaryDirectory
        let expirationDate = Date.now.addingTimeInterval(-60 * 60 * 24)

        guard let urls = try? fileManager.contentsOfDirectory(
            at: rootURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for url in urls where url.lastPathComponent.hasPrefix(filePrefix) {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            let modifiedAt = values?.contentModificationDate ?? .distantPast
            if modifiedAt < expirationDate {
                try? fileManager.removeItem(at: url)
            }
        }
    }

}

private struct ConversationExportSheet: View {
    let title: String
    let subtitle: String?
    let turns: [ProjectedTurn]

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [
                    Color(red: 0.98, green: 0.97, blue: 0.94),
                    Color(red: 0.94, green: 0.96, blue: 0.99)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(alignment: .leading, spacing: 22) {
                headerCard

                ForEach(turns) { turn in
                    ConversationExportTurnCard(turn: turn)
                }
            }
            .padding(32)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 42, weight: .bold, design: .rounded))
                .foregroundStyle(Color.black.opacity(0.88))

            if let subtitle, subtitle.isEmpty == false {
                Text(subtitle)
                    .font(.system(size: 20, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.black.opacity(0.68))
            }

            Text(Date.now, format: .dateTime.year().month().day().hour().minute())
                .font(.system(size: 18, weight: .medium, design: .rounded))
                .foregroundStyle(Color.black.opacity(0.52))
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        )
    }
}

private struct ConversationExportTurnCard: View {
    let turn: ProjectedTurn

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Text(turn.role.displayName)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.black.opacity(0.82))

                Spacer(minLength: 12)

                Text(turn.createdAt, format: .dateTime.month().day().hour().minute())
                    .font(.system(size: 16, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.black.opacity(0.44))
            }

            ExportRenderedMarkdownText(
                sourceText: exportText,
                alignment: .leading
            )
            .foregroundStyle(Color.black.opacity(0.9))
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(backgroundColor, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.black.opacity(0.05), lineWidth: 1)
        )
    }

    private var exportText: String {
        let text = turn.displayText.isEmpty ? turn.contentPreview : turn.displayText
        if turn.role == .assistant,
           turn.status == .failed,
           (
                text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                AppLocalization.isThinkingPlaceholderText(text)
           ) {
            return AppLocalization.generationFailedLabel
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           turn.role == .assistant,
           (turn.status == .pending || turn.status == .generating) {
            return "● ● ●"
        }
        return text
    }

    private var backgroundColor: Color {
        switch turn.role {
        case .user:
            return Color(red: 0.88, green: 0.93, blue: 1.0)
        case .assistant:
            return .white
        case .system:
            return Color(red: 0.96, green: 0.94, blue: 0.88)
        case .tool:
            return Color(red: 0.92, green: 0.96, blue: 0.93)
        }
    }
}

private struct ExportRenderedMarkdownText: View {
    private struct ExportMarkdownTable {
        let headers: [String]
        let rows: [[String]]
    }

    private enum ExportMarkdownBlock {
        case markdown(String)
        case table(ExportMarkdownTable)
    }

    let sourceText: String
    let alignment: Alignment

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(Array(renderBlocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .markdown(let text):
                    Text(parsedAttributedString(for: text))
                        .font(.system(size: 24))
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: alignment)
                        .fixedSize(horizontal: false, vertical: true)
                case .table(let table):
                    exportTableView(table)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment)
    }

    private var renderBlocks: [ExportMarkdownBlock] {
        parseBlocks(from: markdownSourceText)
    }

    private func parsedAttributedString(for text: String) -> AttributedString {
        // Split by newlines and join with explicit "\n" characters so that
        // SwiftUI Text renders line breaks. ImageRenderer discards the
        // PresentationIntent attributes that Foundation's full markdown
        // parser produces, so we detect block-level syntax (headers, lists,
        // blockquotes) ourselves and apply formatting manually.
        let lines = text.components(separatedBy: "\n")
        var result = AttributedString()

        for (index, line) in lines.enumerated() {
            if index > 0 {
                result += AttributedString("\n")
            }

            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                continue
            }

            result += renderedMarkdownLine(trimmed)
        }

        return result
    }

    private static let headerPattern = try! NSRegularExpression(pattern: #"^(#{1,6})\s+(.+)$"#)
    private static let unorderedListPattern = try! NSRegularExpression(pattern: #"^[-*+]\s+(.+)$"#)
    private static let orderedListPattern = try! NSRegularExpression(pattern: #"^(\d+)\.\s+(.+)$"#)
    private static let blockquotePattern = try! NSRegularExpression(pattern: #"^>\s*(.+)$"#)

    private func renderedMarkdownLine(_ line: String) -> AttributedString {
        let nsLine = line as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)

        // Headers: # through ######
        if let match = Self.headerPattern.firstMatch(in: line, range: fullRange) {
            let level = nsLine.substring(with: match.range(at: 1)).count
            let content = nsLine.substring(with: match.range(at: 2))
            var attr = inlineAttributedString(for: content)
            let fontSize: CGFloat = switch level {
            case 1: 32
            case 2: 28
            case 3: 26
            default: 24
            }
            attr.font = .system(size: fontSize, weight: .bold)
            return attr
        }

        // Unordered list items: -, *, +
        if let match = Self.unorderedListPattern.firstMatch(in: line, range: fullRange) {
            let content = nsLine.substring(with: match.range(at: 1))
            return AttributedString("•  ") + inlineAttributedString(for: content)
        }

        // Ordered list items: 1., 2., etc.
        if let match = Self.orderedListPattern.firstMatch(in: line, range: fullRange) {
            let number = nsLine.substring(with: match.range(at: 1))
            let content = nsLine.substring(with: match.range(at: 2))
            return AttributedString("\(number). ") + inlineAttributedString(for: content)
        }

        // Blockquotes: > text
        if let match = Self.blockquotePattern.firstMatch(in: line, range: fullRange) {
            let content = nsLine.substring(with: match.range(at: 1))
            return inlineAttributedString(for: content)
        }

        // Regular text: parse inline markdown (bold, italic, code, links)
        return inlineAttributedString(for: line)
    }

    @ViewBuilder
    private func exportTableView(_ table: ExportMarkdownTable) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
            GridRow {
                ForEach(Array(table.headers.enumerated()), id: \.offset) { _, header in
                    Text(inlineAttributedString(for: header))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.82))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Rectangle()
                .fill(Color.black.opacity(0.08))
                .frame(height: 1)
                .gridCellColumns(max(table.headers.count, 1))

            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                        Text(inlineAttributedString(for: cell))
                            .font(.system(size: 18))
                            .foregroundStyle(Color.black.opacity(0.9))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.03), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.black.opacity(0.05), lineWidth: 1)
        )
    }

    private func inlineAttributedString(for text: String) -> AttributedString {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.isEmpty == false else {
            return AttributedString("")
        }

        do {
            return try AttributedString(
                markdown: normalized,
                options: AttributedString.MarkdownParsingOptions(
                    interpretedSyntax: .inlineOnlyPreservingWhitespace
                )
            )
        } catch {
            return AttributedString(normalized)
        }
    }

    private var markdownSourceText: String {
        let normalized = sourceText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        // Convert display math delimiters to plain formula text on its own line
        let displayMathNormalized = replacingMatches(
            pattern: #"(?s)\\\[\s*(.*?)\s*\\\]"#,
            in: normalized,
            with: "\n$1\n"
        )

        let blockMathNormalized = replacingMatches(
            pattern: #"(?s)\$\$\s*(.*?)\s*\$\$"#,
            in: displayMathNormalized,
            with: "\n$1\n"
        )

        // Strip inline math delimiters, leaving the formula as plain text
        return replacingMatches(
            pattern: #"\\\((.+?)\\\)"#,
            in: blockMathNormalized,
            with: "$1"
        )
    }

    private func replacingMatches(pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return text
        }

        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(
            in: text,
            options: [],
            range: range,
            withTemplate: template
        )
    }

    private func parseBlocks(from text: String) -> [ExportMarkdownBlock] {
        let lines = text.components(separatedBy: "\n")
        var blocks: [ExportMarkdownBlock] = []
        var currentMarkdownLines: [String] = []
        var index = 0

        func flushMarkdown() {
            let markdown = currentMarkdownLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if markdown.isEmpty == false {
                blocks.append(.markdown(markdown))
            }
            currentMarkdownLines.removeAll()
        }

        while index < lines.count {
            if let table = parseTable(in: lines, startingAt: index) {
                flushMarkdown()
                blocks.append(.table(table.table))
                index = table.nextIndex
                continue
            }

            currentMarkdownLines.append(lines[index])
            index += 1
        }

        flushMarkdown()
        return blocks.isEmpty ? [.markdown(text)] : blocks
    }

    private func parseTable(in lines: [String], startingAt startIndex: Int) -> (table: ExportMarkdownTable, nextIndex: Int)? {
        guard startIndex + 1 < lines.count else {
            return nil
        }

        let headerLine = lines[startIndex]
        let separatorLine = lines[startIndex + 1]
        guard isTableRow(headerLine), isTableSeparator(separatorLine) else {
            return nil
        }

        let headers = splitTableRow(headerLine)
        guard headers.isEmpty == false else {
            return nil
        }

        var rows: [[String]] = []
        var index = startIndex + 2
        while index < lines.count, isTableRow(lines[index]) {
            rows.append(normalizedTableRow(splitTableRow(lines[index]), columnCount: headers.count))
            index += 1
        }

        return (
            ExportMarkdownTable(
                headers: normalizedTableRow(headers, columnCount: headers.count),
                rows: rows
            ),
            index
        )
    }

    private func isTableRow(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.contains("|") && trimmed.isEmpty == false
    }

    private func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else {
            return false
        }

        let cells = splitTableRow(trimmed)
        guard cells.isEmpty == false else {
            return false
        }

        return cells.allSatisfy { cell in
            let normalized = cell.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "")
            return normalized.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    private func splitTableRow(_ line: String) -> [String] {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let stripped = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "|"))
        return stripped
            .components(separatedBy: "|")
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private func normalizedTableRow(_ row: [String], columnCount: Int) -> [String] {
        if row.count == columnCount {
            return row
        }

        if row.count > columnCount {
            return Array(row.prefix(columnCount))
        }

        return row + Array(repeating: "", count: columnCount - row.count)
    }
}
