import Foundation
import Markdown

private enum MarkdownHTMLDocumentRenderer {
    static func render(
        document: Document,
        baseURL: URL?,
        settings: MarkdownPDFExportSettings
    ) -> String {
        let body = Array(document.children)
            .map { renderBlock($0, baseURL: baseURL) }
            .joined(separator: "\n")

        let pageSize = settings.pageSize
        let contentWidth = max(settings.contentSize.width, 1)
        let contentHeight = max(settings.contentSize.height, 1)
        return """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        @page {
          size: \(pageSize.width)pt \(pageSize.height)pt;
          margin: 0;
        }
        :root {
          color-scheme: light;
          --text: #1b1b1f;
          --muted: #5f6368;
          --border: rgba(0,0,0,0.12);
          --code-bg: rgba(0,0,0,0.045);
          --quote-bg: rgba(0,0,0,0.025);
          --link: #0b57d0;
          --page-width: \(pageSize.width)pt;
          --page-height: \(pageSize.height)pt;
          --content-width: \(contentWidth)pt;
          --content-height: \(contentHeight)pt;
          --margin-top: \(settings.topMargin)pt;
          --margin-right: \(settings.rightMargin)pt;
          --margin-bottom: \(settings.bottomMargin)pt;
          --margin-left: \(settings.leftMargin)pt;
        }
        * { box-sizing: border-box; }
        html, body {
          margin: 0;
          padding: 0;
          background: white;
          color: var(--text);
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
          font-size: \(settings.baseFontSize)pt;
          line-height: \(settings.lineHeightMultiple);
          -webkit-print-color-adjust: exact;
          print-color-adjust: exact;
        }
        body {
          width: var(--page-width);
          overflow-wrap: break-word;
          word-break: normal;
        }
        #nexus-source {
          position: absolute;
          left: -100000px;
          top: 0;
          width: var(--content-width);
          visibility: hidden;
        }
        #nexus-pages {
          width: var(--page-width);
        }
        .nexus-page {
          width: var(--page-width);
          height: var(--page-height);
          padding: var(--margin-top) var(--margin-right) var(--margin-bottom) var(--margin-left);
          overflow: hidden;
          background: white;
          page-break-after: always;
          break-after: page;
        }
        .nexus-page:last-child {
          page-break-after: auto;
          break-after: auto;
        }
        .nexus-page-content {
          width: 100%;
          height: 100%;
          overflow: hidden;
        }
        h1, h2, h3, h4, h5, h6 {
          margin: 0.9em 0 0.35em;
          line-height: 1.16;
          page-break-after: avoid;
          break-after: avoid-page;
        }
        h1 { font-size: \(settings.baseFontSize * 2.0)pt; }
        h2 { font-size: \(settings.baseFontSize * 1.64)pt; }
        h3 { font-size: \(settings.baseFontSize * 1.34)pt; }
        h4, h5, h6 { font-size: \(settings.baseFontSize * 1.12)pt; }
        p, ul, ol, pre, blockquote, table {
          margin: 0 0 \(settings.paragraphSpacing)pt;
        }
        ul, ol {
          padding-left: 1.45em;
        }
        li {
          margin: 0.24em 0;
          page-break-inside: avoid;
          break-inside: avoid-page;
        }
        pre {
          white-space: pre-wrap;
          background: var(--code-bg);
          border: 1px solid var(--border);
          border-radius: 12px;
          padding: 12pt 14pt;
          font-family: ui-monospace, "SF Mono", Menlo, Monaco, monospace;
          font-size: \(settings.codeBlockFontSize)pt;
        }
        code {
          font-family: ui-monospace, "SF Mono", Menlo, Monaco, monospace;
          font-size: 0.94em;
        }
        blockquote {
          margin-left: 0;
          padding: 0.2em 0 0.2em 0.9em;
          border-left: 3px solid rgba(0,0,0,0.22);
          background: var(--quote-bg);
        }
        a {
          color: var(--link);
          text-decoration: underline;
        }
        img {
          max-width: 100%;
          height: auto;
          display: block;
          margin: 0.4em 0 0.8em;
        }
        hr {
          border: 0;
          border-top: 1px solid var(--border);
          margin: 0.8em 0;
        }
        table {
          width: 100%;
          border-collapse: collapse;
          font-size: 0.96em;
        }
        th, td {
          text-align: left;
          vertical-align: top;
          padding: 6pt 8pt;
          border: 1px solid var(--border);
        }
        th {
          background: rgba(0,0,0,0.035);
        }
        </style>
        </head>
        <body>
        <div id="nexus-source">\(body)</div>
        <div id="nexus-pages"></div>
        <script>
        window.__nexusPaginationReady = false;
        window.__nexusPaginationMetrics = { pageCount: 0 };

        (function() {
          const pageHeight = \(pageSize.height);
          const contentHeight = \(contentHeight);

          function createPage() {
            const page = document.createElement('section');
            page.className = 'nexus-page';
            const content = document.createElement('div');
            content.className = 'nexus-page-content';
            page.appendChild(content);
            return { page, content };
          }

          function paginate() {
            const source = document.getElementById('nexus-source');
            const pages = document.getElementById('nexus-pages');
            if (!source || !pages) {
              window.__nexusPaginationReady = true;
              return;
            }

            const nodes = Array.from(source.children);
            pages.replaceChildren();

            if (nodes.length === 0) {
              const emptyPage = createPage();
              pages.appendChild(emptyPage.page);
              source.remove();
              window.__nexusPaginationMetrics = { pageCount: 1, pageHeight };
              window.__nexusPaginationReady = true;
              return;
            }

            let current = createPage();
            pages.appendChild(current.page);

            for (const node of nodes) {
              current.content.appendChild(node);
              const overflow = current.content.scrollHeight - contentHeight;
              if (overflow > 1 && current.content.children.length > 1) {
                current.content.removeChild(node);
                current = createPage();
                pages.appendChild(current.page);
                current.content.appendChild(node);
              }
            }

            source.remove();
            window.__nexusPaginationMetrics = {
              pageCount: pages.children.length,
              pageHeight
            };
            window.__nexusPaginationReady = true;
          }

          window.addEventListener('load', function() {
            requestAnimationFrame(function() {
              requestAnimationFrame(paginate);
            });
          }, { once: true });
        })();
        </script>
        </body>
        </html>
        """
    }

    private static func renderBlock(_ markup: any Markup, baseURL: URL?) -> String {
        switch markup {
        case let heading as Heading:
            return "<h\(heading.level)>\(renderInlineChildren(of: heading, baseURL: baseURL))</h\(heading.level)>"
        case let paragraph as Paragraph:
            if let image = MarkdownImageResolver.standaloneImage(from: paragraph) {
                return renderImage(image, baseURL: baseURL)
            }
            return "<p>\(renderInlineChildren(of: paragraph, baseURL: baseURL))</p>"
        case let codeBlock as CodeBlock:
            return "<pre><code>\(escapeHTML(codeBlock.code))</code></pre>"
        case _ as ThematicBreak:
            return "<hr>"
        case let blockQuote as BlockQuote:
            let inner = Array(blockQuote.children).map { renderBlock($0, baseURL: baseURL) }.joined(separator: "\n")
            return "<blockquote>\(inner)</blockquote>"
        case let unorderedList as UnorderedList:
            let items = Array(unorderedList.children).map { "<li>\(renderListItem($0, baseURL: baseURL))</li>" }.joined(separator: "\n")
            return "<ul>\(items)</ul>"
        case let orderedList as OrderedList:
            let items = Array(orderedList.children).map { "<li>\(renderListItem($0, baseURL: baseURL))</li>" }.joined(separator: "\n")
            return "<ol>\(items)</ol>"
        default:
            return Array(markup.children).map { renderBlock($0, baseURL: baseURL) }.joined(separator: "\n")
        }
    }

    private static func renderListItem(_ markup: any Markup, baseURL: URL?) -> String {
        Array(markup.children).map { child in
            if child is Paragraph {
                return renderInlineChildren(of: child, baseURL: baseURL)
            }
            return renderBlock(child, baseURL: baseURL)
        }.joined(separator: "\n")
    }

    private static func renderInlineChildren(of markup: any Markup, baseURL: URL?) -> String {
        Array(markup.children).map { renderInline($0, baseURL: baseURL) }.joined()
    }

    private static func renderInline(_ markup: any Markup, baseURL: URL?) -> String {
        switch markup {
        case let text as Markdown.Text:
            return escapeHTML(text.string)
        case _ as SoftBreak:
            return " "
        case _ as LineBreak:
            return "<br>"
        case let emphasis as Emphasis:
            return "<em>\(renderInlineChildren(of: emphasis, baseURL: baseURL))</em>"
        case let strong as Strong:
            return "<strong>\(renderInlineChildren(of: strong, baseURL: baseURL))</strong>"
        case let inlineCode as InlineCode:
            return "<code>\(escapeHTML(inlineCode.code))</code>"
        case let link as Markdown.Link:
            let href = escapeHTMLAttribute(link.destination ?? "")
            return "<a href=\"\(href)\">\(renderInlineChildren(of: link, baseURL: baseURL))</a>"
        case let image as Markdown.Image:
            return renderImage(image, baseURL: baseURL)
        default:
            return renderInlineChildren(of: markup, baseURL: baseURL)
        }
    }

    private static func renderImage(_ image: Markdown.Image, baseURL: URL?) -> String {
        let source = resolvedImageSource(for: image, baseURL: baseURL) ?? (image.source ?? "")
        let alt = escapeHTML(markdownImageAltText(for: image))
        return "<img src=\"\(escapeHTMLAttribute(source))\" alt=\"\(alt)\">"
    }

    private static func resolvedImageSource(for image: Markdown.Image, baseURL: URL?) -> String? {
        guard let rawSource = image.source?.trimmingCharacters(in: .whitespacesAndNewlines), rawSource.isEmpty == false else {
            return nil
        }
        if rawSource.hasPrefix("http://") || rawSource.hasPrefix("https://") || rawSource.hasPrefix("file://") || rawSource.hasPrefix("data:") {
            return rawSource
        }
        guard let baseURL else {
            return rawSource
        }
        return baseURL.appending(path: rawSource, directoryHint: .notDirectory).absoluteString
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

    private static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func escapeHTMLAttribute(_ text: String) -> String {
        escapeHTML(text)
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}
