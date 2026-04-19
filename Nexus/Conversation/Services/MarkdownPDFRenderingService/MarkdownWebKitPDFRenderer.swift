import Foundation
import WebKit
import PDFKit
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

private enum MarkdownWebKitPDFRenderer {
    @MainActor
    static func renderPDF(
        html: String,
        baseURL: URL?,
        settings: MarkdownPDFExportSettings
    ) async throws -> Data {
        let configuration = WKWebViewConfiguration()
        let webView = WKWebView(frame: CGRect(origin: .zero, size: settings.pageSize), configuration: configuration)
        let navigationDelegate = MarkdownPDFNavigationDelegate()
        webView.navigationDelegate = navigationDelegate
        webView.setValue(false, forKey: "drawsBackground")
        webView.frame = CGRect(origin: .zero, size: settings.pageSize)
        webView.loadHTMLString(html, baseURL: baseURL)
        try await navigationDelegate.waitForLoad()
        try await awaitPagination(in: webView)

        try await Task.sleep(for: .milliseconds(120))

        #if os(macOS)
        return try await renderPaginatedPDFOnMac(webView: webView, settings: settings)
        #elseif os(iOS)
        return try renderPaginatedPDFOniOS(webView: webView, settings: settings)
        #else
        throw MarkdownPDFRenderError.pdfEncodingFailed
        #endif
    }

#if os(macOS)
    @MainActor
    private static func renderPaginatedPDFOnMac(
        webView: WKWebView,
        settings: MarkdownPDFExportSettings
    ) async throws -> Data {
        let pageCount = try await paginatedPageCount(in: webView)
        let document = PDFDocument()

        for pageIndex in 0..<max(pageCount, 1) {
            let configuration = WKPDFConfiguration()
            configuration.rect = CGRect(
                x: 0,
                y: CGFloat(pageIndex) * settings.pageSize.height,
                width: settings.pageSize.width,
                height: settings.pageSize.height
            )

            let pageData = try await withCheckedThrowingContinuation { continuation in
                webView.createPDF(configuration: configuration) { result in
                    switch result {
                    case .success(let data):
                        continuation.resume(returning: data)
                    case .failure(let error):
                        continuation.resume(throwing: error)
                    }
                }
            }

            guard let pageDocument = PDFDocument(data: pageData),
                  let page = pageDocument.page(at: 0) else {
                throw MarkdownPDFRenderError.pdfEncodingFailed
            }
            document.insert(page, at: document.pageCount)
        }

        guard let data = document.dataRepresentation() else {
            throw MarkdownPDFRenderError.pdfEncodingFailed
        }
        return data
    }
#elseif os(iOS)
    @MainActor
    private static func renderPaginatedPDFOniOS(
        webView: WKWebView,
        settings: MarkdownPDFExportSettings
    ) throws -> Data {
        let printFormatter = webView.viewPrintFormatter()
        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(printFormatter, startingAtPageAt: 0)

        let paperRect = CGRect(origin: .zero, size: settings.pageSize)
        let printableRect = CGRect(
            x: settings.leftMargin,
            y: settings.topMargin,
            width: settings.contentSize.width,
            height: settings.contentSize.height
        )
        renderer.setValue(NSValue(cgRect: paperRect), forKey: "paperRect")
        renderer.setValue(NSValue(cgRect: printableRect), forKey: "printableRect")

        let pdfRenderer = UIGraphicsPDFRenderer(bounds: paperRect)
        return pdfRenderer.pdfData { context in
            let pageCount = renderer.numberOfPages
            for pageIndex in 0..<pageCount {
                context.beginPage()
                renderer.drawPage(at: pageIndex, in: paperRect)
            }
        }
    }
#endif

    @MainActor
    private static func awaitPagination(in webView: WKWebView) async throws {
        for _ in 0..<100 {
            if let ready = try await evaluateJavaScript("window.__nexusPaginationReady === true", in: webView) as? Bool,
               ready {
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw MarkdownPDFRenderError.pdfEncodingFailed
    }

    @MainActor
    private static func paginatedPageCount(in webView: WKWebView) async throws -> Int {
        if let value = try await evaluateJavaScript("window.__nexusPaginationMetrics?.pageCount ?? 0", in: webView) as? NSNumber {
            return max(value.intValue, 1)
        }
        return 1
    }

    @MainActor
    private static func evaluateJavaScript(
        _ script: String,
        in webView: WKWebView
    ) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            webView.evaluateJavaScript(script) { value, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: value)
                }
            }
        }
    }
}

@MainActor
private final class MarkdownPDFNavigationDelegate: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Void, Error>?
    private var hasFinished = false

    func waitForLoad() async throws {
        if hasFinished {
            return
        }
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hasFinished = true
        continuation?.resume()
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }
}
