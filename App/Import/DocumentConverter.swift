import UIKit
import UniformTypeIdentifiers
import WebKit

/// Converts Office, HTML, RTF and text documents to PDF pages with the
/// system's own renderers: WebKit (which shows Office files through Quick
/// Look) and the text print formatter. Pages are A4, landscape for
/// presentations and spreadsheets.
@MainActor
final class DocumentConverter: NSObject, WKNavigationDelegate {
    enum ConversionError: LocalizedError {
        case unreadable, empty, timedOut
        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "파일을 읽을 수 없습니다.")
            case .empty: String(localized: "변환된 페이지가 없습니다.")
            case .timedOut: String(localized: "변환 시간이 너무 오래 걸립니다.")
            }
        }
    }

    static func pdf(from url: URL) async throws -> Data {
        // Work on a private copy: the picked file is security-scoped and WebKit needs read access to its folder.
        let folder = URL.temporaryDirectory.appending(path: "Convert-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let copy = folder.appending(path: url.lastPathComponent)
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        try FileManager.default.copyItem(at: url, to: copy)

        let type = UTType(filenameExtension: copy.pathExtension)
        let landscape = [UTType("org.openxmlformats.presentationml.presentation"), UTType("com.microsoft.powerpoint.ppt"),
                         UTType("org.openxmlformats.spreadsheetml.sheet"), UTType("com.microsoft.excel.xls")]
            .contains { $0 != nil && type?.conforms(to: $0!) == true }
        let paper = landscape ? CGRect(x: 0, y: 0, width: 842, height: 595) : CGRect(x: 0, y: 0, width: 595, height: 842)

        let formatter: UIPrintFormatter
        if type?.conforms(to: .plainText) == true || type?.conforms(to: .rtf) == true {
            formatter = try textFormatter(for: copy, isRTF: type?.conforms(to: .rtf) == true)
            return try render(formatter, paper: paper)
        }
        let converter = DocumentConverter()
        return try await converter.convertWithWebKit(copy, paper: paper)
    }

    // MARK: Text and RTF

    private static func textFormatter(for url: URL, isRTF: Bool) throws -> UIPrintFormatter {
        let text: NSAttributedString
        if isRTF {
            guard let rtf = try? NSAttributedString(url: url, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                                    documentAttributes: nil) else { throw ConversionError.unreadable }
            text = rtf
        } else {
            guard let data = try? Data(contentsOf: url) else { throw ConversionError.unreadable }
            let string = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
                    CFStringEncoding(CFStringEncodings.EUC_KR.rawValue))))
                ?? String(decoding: data, as: UTF8.self)
            text = NSAttributedString(string: string, attributes: [.font: UIFont.systemFont(ofSize: 12)])
        }
        return UISimpleTextPrintFormatter(attributedText: text)
    }

    // MARK: WebKit (Office, HTML)

    private var webView: WKWebView?
    private var loaded: CheckedContinuation<Void, Error>?

    private func convertWithWebKit(_ url: URL, paper: CGRect) async throws -> Data {
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: paper.width, height: paper.height))
        webView.navigationDelegate = self
        self.webView = webView
        defer { self.webView = nil }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            loaded = continuation
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(30))
                self?.finishLoading(ConversionError.timedOut)
            }
        }
        // Office documents finish laying out a moment after the load completes.
        try? await Task.sleep(for: .milliseconds(600))
        return try Self.render(webView.viewPrintFormatter(), paper: paper)
    }

    private func finishLoading(_ error: Error?) {
        guard let loaded else { return }
        self.loaded = nil
        if let error { loaded.resume(throwing: error) } else { loaded.resume() }
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated { finishLoading(nil) }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        MainActor.assumeIsolated { finishLoading(error) }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        MainActor.assumeIsolated { finishLoading(error) }
    }

    // MARK: Printing to PDF

    private static func render(_ formatter: UIPrintFormatter, paper: CGRect) throws -> Data {
        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(formatter, startingAtPageAt: 0)
        // The page renderer only takes its paper size through these keys.
        renderer.setValue(NSValue(cgRect: paper), forKey: "paperRect")
        renderer.setValue(NSValue(cgRect: paper.insetBy(dx: 36, dy: 36)), forKey: "printableRect")
        let count = renderer.numberOfPages
        guard count > 0 else { throw ConversionError.empty }
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, paper, nil)
        renderer.prepare(forDrawingPages: NSRange(location: 0, length: count))
        for index in 0..<count {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: index, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()
        return data as Data
    }
}
