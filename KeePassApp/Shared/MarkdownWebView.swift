import SwiftUI
import WebKit

struct MarkdownWebView: View {
    let markdown: String
    let lastUpdated: Date?

    var body: some View {
        MarkdownWebViewRepresentable(markdown: markdown, lastUpdated: lastUpdated)
    }
}

// MARK: - Platform-specific representable

#if os(iOS) || os(visionOS)
private struct MarkdownWebViewRepresentable: UIViewRepresentable {
    let markdown: String
    let lastUpdated: Date?

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")

        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.scrollView.backgroundColor = .clear

        context.coordinator.loadInitialContent(into: view, markdown: markdown, date: lastUpdated)
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.updateContent(markdown: markdown, date: lastUpdated, in: uiView)
    }

    func makeCoordinator() -> WebViewCoordinator { WebViewCoordinator() }
}
#elseif os(macOS)
private struct MarkdownWebViewRepresentable: NSViewRepresentable {
    let markdown: String
    let lastUpdated: Date?

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.setValue(true, forKey: "allowFileAccessFromFileURLs")

        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.setValue(false, forKey: "drawsBackground")

        context.coordinator.loadInitialContent(into: view, markdown: markdown, date: lastUpdated)
        return view
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        context.coordinator.updateContent(markdown: markdown, date: lastUpdated, in: nsView)
    }

    func makeCoordinator() -> WebViewCoordinator { WebViewCoordinator() }
}
#endif

// MARK: - Coordinator

private class WebViewCoordinator: NSObject, WKNavigationDelegate {
    private var hasLoadedTemplate = false
    private var isInitialLoad = true

    func loadInitialContent(into webView: WKWebView, markdown: String, date: Date?) {
        // 先尝试从 Resources 子目录加载，再尝试根目录
        let possiblePaths = [
            Bundle.main.url(forResource: "Resources/faq-template", withExtension: "html"),
            Bundle.main.url(forResource: "faq-template", withExtension: "html")
        ].compactMap { $0 }

        guard let templateURL = possiblePaths.first else {
            print("[Help] faq-template.html not found in bundle")
            print("[Help] Bundle path:", Bundle.main.bundlePath)
            return
        }
        print("[Help] Loading template from:", templateURL.path)
        webView.loadFileURL(templateURL, allowingReadAccessTo: templateURL.deletingLastPathComponent())
        pendingMarkdown = markdown
        pendingDate = date
    }

    private var pendingMarkdown: String?
    private var pendingDate: Date?

    func updateContent(markdown: String, date: Date?, in webView: WKWebView) {
        if hasLoadedTemplate {
            injectContent(markdown: markdown, date: date, into: webView)
        } else {
            pendingMarkdown = markdown
            pendingDate = date
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hasLoadedTemplate = true
        if let md = pendingMarkdown {
            injectContent(markdown: md, date: pendingDate, into: webView)
            pendingMarkdown = nil
            pendingDate = nil
        }
    }

    private func injectContent(markdown: String, date: Date?, into webView: WKWebView) {
        let dateStr = date.map { formattedDate($0) } ?? ""
        let escapedMD = javaScriptStringLiteral(markdown)
        let escapedDate = javaScriptStringLiteral(dateStr)
        let js = "window.renderContent(\(escapedMD), \(escapedDate));"
        webView.evaluateJavaScript(js) { _, error in
            if let error = error {
                print("[Help] JS inject error: \(error)")
            }
        }
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if isInitialLoad {
            isInitialLoad = false
            decisionHandler(.allow)
            return
        }

        if navigationAction.navigationType == .linkActivated,
           let url = navigationAction.request.url,
           url.scheme == "https" || url.scheme == "http" {
            #if os(iOS) || os(visionOS)
            UIApplication.shared.open(url)
            #elseif os(macOS)
            NSWorkspace.shared.open(url)
            #endif
            decisionHandler(.cancel)
            return
        }

        decisionHandler(.cancel)
    }
}

// MARK: - Utilities

private func formattedDate(_ date: Date) -> String {
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier: "zh_CN")
    fmt.dateStyle = .medium
    fmt.timeStyle = .short
    return fmt.string(from: date)
}

private func javaScriptStringLiteral(_ string: String) -> String {
    if let data = try? JSONSerialization.data(withJSONObject: [string], options: []),
       let json = String(data: data, encoding: .utf8),
       json.count >= 2 {
        return String(json.dropFirst().dropLast())
    }
    let escaped = string
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
        .replacingOccurrences(of: "\n", with: "\\n")
        .replacingOccurrences(of: "\r", with: "\\r")
        .replacingOccurrences(of: "\t", with: "\\t")
    return "\"\(escaped)\""
}
