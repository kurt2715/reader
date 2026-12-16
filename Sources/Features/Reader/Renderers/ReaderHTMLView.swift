import SwiftUI
import WebKit

struct ReaderHTMLView: NSViewRepresentable {
    let htmlBody: String
    let fontSize: Double
    let fontColor: ReaderFontColor
    let progressKey: String
    let tableOfContents: [BookTOCItem]

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        let navigationManager = ReadingNavigationManager.shared
        let searchManager = ReadingSearchManager.shared
        let tocManager = ReadingTOCManager.shared
        let progressStore = ReadingProgressStore.shared
        var lastHTMLBody: String?
        var pendingStyleScript: String?
        var pendingInitialRestoreRatio: Double?
        var pendingInitialRestoreBlockID: String?
        var pendingInitialRestoreBlockOffset: Double?
        var didCompleteInitialRestore = false
        var progressKey: String = ""
        var searchOwnerID: String = ""
        var tocOwnerID: String = ""
        var tocItems: [BookTOCItem] = []
        weak var webView: WKWebView?
        weak var observedWindow: NSWindow?
        var lastStyleSignature: String?

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let script = pendingStyleScript else { return }
            webView.evaluateJavaScript(script, completionHandler: nil)
            pendingStyleScript = nil
            refreshChapters()

            let restoreRatio = pendingInitialRestoreRatio
            let restoreBlockID = pendingInitialRestoreBlockID
            let restoreBlockOffset = pendingInitialRestoreBlockOffset
            pendingInitialRestoreRatio = nil
            pendingInitialRestoreBlockID = nil
            pendingInitialRestoreBlockOffset = nil

            if restoreRatio != nil || restoreBlockID != nil {
                let ratio = restoreRatio ?? 0
                let blockIDLiteral = restoreBlockID.flatMap(Self.jsStringLiteral) ?? "null"
                let blockOffsetLiteral = restoreBlockOffset.map { "\($0)" } ?? "null"
                let script = """
                (() => {
                  window.__readerRestoreInitialPosition && window.__readerRestoreInitialPosition(\(ratio), \(blockIDLiteral), \(blockOffsetLiteral));
                })();
                """
                webView.evaluateJavaScript(script) { _, _ in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        self.didCompleteInitialRestore = true
                    }
                }
            } else {
                didCompleteInitialRestore = true
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard navigationAction.navigationType == .linkActivated else {
                decisionHandler(.allow)
                return
            }

            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            let absolute = url.absoluteString
            let lower = absolute.lowercased()
            let isExternal = lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:")
            guard !isExternal else {
                decisionHandler(.allow)
                return
            }

            let hasFragment = absolute.contains("#")
            let isSamePageLike = lower.hasPrefix("about:blank") || lower.hasPrefix("file://")
            let shouldHandleInternally = hasFragment || isSamePageLike
            guard shouldHandleInternally else {
                decisionHandler(.allow)
                return
            }

            webView.evaluateJavaScript("window.__readerPushPos && window.__readerPushPos();") { result, _ in
                let depth = Self.jsInt(result)
                Task { @MainActor in
                    self.navigationManager.updateCanGoBack(depth > 0)
                }
            }

            if let hrefLiteral = Self.jsStringLiteral(absolute) {
                webView.evaluateJavaScript("window.__readerJumpToHref && window.__readerJumpToHref(\(hrefLiteral));", completionHandler: nil)
            }
            decisionHandler(.cancel)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "readerNav" else { return }
            guard let payload = message.body as? [String: Any] else { return }

            if let messageType = payload["type"] as? String {
                switch messageType {
                case "stack":
                    let depth = Self.jsInt(payload["depth"])
                    Task { @MainActor in
                        navigationManager.updateCanGoBack(depth > 0)
                    }
                case "scroll":
                    guard didCompleteInitialRestore else { return }
                    let ratio = payload["ratio"] as? Double ?? 0
                    let blockID = payload["blockID"] as? String
                    let blockOffset = payload["blockOffset"] as? Double
                    progressStore.saveHTMLPosition(ratio: ratio, blockID: blockID, blockOffset: blockOffset, for: progressKey)
                default:
                    break
                }
            }
        }

        func seek(to ratio: Double) {
            webView?.evaluateJavaScript("window.__readerSeek?.(\(ratio))", completionHandler: nil)
        }

        func refreshChapters() {
            let items = tocItems.flatMap(\.flattened)
            guard !items.isEmpty else { return }
            webView?.callAsyncJavaScript("return window.__readerChapters?.(tokens) ?? []",
                arguments: ["tokens": items.map(\.token)], in: nil, in: .page) { [weak self] result in
                guard let self, case let .success(value) = result, let ratios = value as? [Double] else { return }
                let stops = zip(items, ratios).compactMap { item, ratio in
                    ratio >= 0 ? ChapterStop(fraction: ratio, title: item.title) : nil
                }
                self.navigationManager.setChapters(stops, owner: self)
            }
        }

        func registerBackHandler() {
            navigationManager.register(
                owner: self,
                seek: { [weak self] in self?.seek(to: $0) },
                refresh: { [weak self] in self?.refreshChapters() },
                pushCurrentPositionAction: { [weak self] in
                    self?.pushCurrentPosition()
                },
                goBackAction: { [weak self] in
                    self?.goBackToPreviousPosition()
                },
                canGoBack: false
            )
        }

        func goBackToPreviousPosition() {
            guard let webView else { return }
            webView.evaluateJavaScript("window.__readerGoBackPos && window.__readerGoBackPos();") { result, _ in
                let depth = Self.jsInt(result)
                Task { @MainActor in
                    self.navigationManager.updateCanGoBack(depth > 0)
                }
            }
        }

        func pushCurrentPosition() {
            guard let webView else { return }
            webView.evaluateJavaScript("window.__readerPushPos && window.__readerPushPos();") { result, _ in
                let depth = Self.jsInt(result)
                Task { @MainActor in
                    self.navigationManager.updateCanGoBack(depth > 0)
                }
            }
        }

        func page(by direction: Int) {
            guard let webView else { return }
            webView.evaluateJavaScript("window.__readerPage && window.__readerPage(\(direction));", completionHandler: nil)
        }

        func registerSearchProvider() {
            guard let webView else { return }
            searchOwnerID = "html:\(progressKey)"
            searchManager.register(
                owner: searchOwnerID,
                provider: ReaderSearchProvider(
                    search: { query, completion in
                        guard let queryLiteral = Self.jsStringLiteral(query) else {
                            completion([])
                            return
                        }
                        let script = "window.__readerSearch && window.__readerSearch(\(queryLiteral));"
                        webView.evaluateJavaScript(script) { result, _ in
                            guard let rows = result as? [[String: Any]] else {
                                completion([])
                                return
                            }
                            let mapped = rows.compactMap { row -> ReaderSearchResult? in
                                guard let id = row["id"] as? String,
                                      let token = row["token"] as? String,
                                      let excerpt = row["excerpt"] as? String else {
                                    return nil
                                }
                                let detail = row["detail"] as? String ?? "网页匹配"
                                return ReaderSearchResult(id: id, token: token, excerpt: excerpt, detail: detail)
                            }
                            completion(mapped)
                        }
                    },
                    activate: { token in
                        guard let tokenLiteral = Self.jsStringLiteral(token) else { return }
                        let script = """
                        (() => {
                          const depth = window.__readerPushPos ? window.__readerPushPos() : 0;
                          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.readerNav) {
                            window.webkit.messageHandlers.readerNav.postMessage({ type: 'stack', depth });
                          }
                          return window.__readerJumpToSearchToken && window.__readerJumpToSearchToken(\(tokenLiteral));
                        })();
                        """
                        webView.evaluateJavaScript(script, completionHandler: nil)
                    }
                )
            )
        }

        func unregisterSearchProvider() {
            if !searchOwnerID.isEmpty {
                searchManager.unregister(owner: searchOwnerID)
            }
        }

        func registerTOCProvider() {
            tocOwnerID = "toc:html:\(progressKey)"
            tocManager.register(
                owner: tocOwnerID,
                provider: ReaderTOCProvider(
                    items: { [weak self] in
                        self?.tocItems ?? []
                    },
                    activate: { [weak self] token in
                        self?.jumpToTOCToken(token)
                    }
                )
            )
        }

        func unregisterTOCProvider() {
            if !tocOwnerID.isEmpty {
                tocManager.unregister(owner: tocOwnerID)
            }
        }

        func clearBackHandlerIfOwned() {
            navigationManager.clear(owner: self)
        }

        func attachWindowResizeObserversIfNeeded(for view: NSView) {
            guard let window = view.window else { return }
            if observedWindow === window { return }
            detachWindowResizeObservers()
            observedWindow = window
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(onWindowWillStartLiveResize(_:)),
                name: NSWindow.willStartLiveResizeNotification,
                object: window
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(onWindowDidEndLiveResize(_:)),
                name: NSWindow.didEndLiveResizeNotification,
                object: window
            )
        }

        func detachWindowResizeObservers() {
            if let observedWindow {
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSWindow.willStartLiveResizeNotification,
                    object: observedWindow
                )
                NotificationCenter.default.removeObserver(
                    self,
                    name: NSWindow.didEndLiveResizeNotification,
                    object: observedWindow
                )
            }
            observedWindow = nil
        }

        @objc func onWindowWillStartLiveResize(_ notification: Notification) {
            guard notification.object as? NSWindow === observedWindow else { return }
            webView?.evaluateJavaScript("window.__readerCaptureResizeAnchor && window.__readerCaptureResizeAnchor();", completionHandler: nil)
        }

        @objc func onWindowDidEndLiveResize(_ notification: Notification) {
            guard notification.object as? NSWindow === observedWindow else { return }
            webView?.evaluateJavaScript("window.__readerRestoreResizeAnchor && window.__readerRestoreResizeAnchor();", completionHandler: nil)
        }

        private func jumpToTOCToken(_ token: String) {
            guard let webView else { return }
            if let tokenLiteral = Self.jsStringLiteral(token) {
                let script = """
                (() => {
                  const depth = window.__readerPushPos ? window.__readerPushPos() : 0;
                  if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.readerNav) {
                    window.webkit.messageHandlers.readerNav.postMessage({ type: 'stack', depth });
                  }
                  return window.__readerJumpToHref && window.__readerJumpToHref('#' + \(tokenLiteral));
                })();
                """
                webView.evaluateJavaScript(script, completionHandler: nil)
            }
        }


        private static func jsStringLiteral(_ text: String) -> String? {
            guard let data = try? JSONSerialization.data(withJSONObject: [text]),
                  let encoded = String(data: data, encoding: .utf8),
                  encoded.count >= 2 else {
                return nil
            }
            return String(encoded.dropFirst().dropLast())
        }

        private static func jsInt(_ value: Any?) -> Int {
            if let intValue = value as? Int { return intValue }
            if let number = value as? NSNumber { return number.intValue }
            if let doubleValue = value as? Double { return Int(doubleValue) }
            return 0
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class PagingWebView: WKWebView {
        weak var readerCoordinator: Coordinator?

        override func keyDown(with event: NSEvent) {
            switch event.specialKey {
            case .leftArrow, .pageUp:
                readerCoordinator?.page(by: -1)
            case .rightArrow, .pageDown:
                readerCoordinator?.page(by: 1)
            default:
                super.keyDown(with: event)
            }
        }
    }

    func makeNSView(context: Context) -> WKWebView {
        let userContentController = WKUserContentController()
        userContentController.add(context.coordinator, name: "readerNav")
        userContentController.addUserScript(WKUserScript(
            source: Self.positionTrackingScript,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        ))

        let config = WKWebViewConfiguration()
        config.userContentController = userContentController
        let webView = PagingWebView(frame: .zero, configuration: config)
        webView.readerCoordinator = context.coordinator
        webView.navigationDelegate = context.coordinator
        context.coordinator.progressKey = progressKey
        context.coordinator.searchOwnerID = "html:\(progressKey)"
        context.coordinator.tocItems = tableOfContents
        context.coordinator.tocOwnerID = "toc:html:\(progressKey)"
        let initialProgress = context.coordinator.progressStore.progress(for: progressKey)
        context.coordinator.pendingInitialRestoreRatio = initialProgress?.textScrollRatio
        context.coordinator.pendingInitialRestoreBlockID = initialProgress?.htmlBlockID
        context.coordinator.pendingInitialRestoreBlockOffset = initialProgress?.htmlBlockOffset
        context.coordinator.didCompleteInitialRestore = false
        context.coordinator.webView = webView
        webView.setValue(false, forKey: "drawsBackground")
        webView.loadHTMLString(htmlDocument(for: htmlBody), baseURL: nil)
        context.coordinator.lastHTMLBody = htmlBody
        context.coordinator.lastStyleSignature = styleSignature
        context.coordinator.pendingStyleScript = styleUpdateScript(preservingPosition: false)
        DispatchQueue.main.async {
            context.coordinator.registerBackHandler()
            context.coordinator.registerSearchProvider()
            context.coordinator.registerTOCProvider()
            context.coordinator.attachWindowResizeObserversIfNeeded(for: webView)
        }
        return webView
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        context.coordinator.attachWindowResizeObserversIfNeeded(for: nsView)
        if context.coordinator.progressKey != progressKey {
            context.coordinator.unregisterSearchProvider()
            context.coordinator.unregisterTOCProvider()
            context.coordinator.progressKey = progressKey
            context.coordinator.searchOwnerID = "html:\(progressKey)"
            context.coordinator.tocOwnerID = "toc:html:\(progressKey)"
            let progress = context.coordinator.progressStore.progress(for: progressKey)
            context.coordinator.pendingInitialRestoreRatio = progress?.textScrollRatio
            context.coordinator.pendingInitialRestoreBlockID = progress?.htmlBlockID
            context.coordinator.pendingInitialRestoreBlockOffset = progress?.htmlBlockOffset
            context.coordinator.didCompleteInitialRestore = false
            context.coordinator.registerSearchProvider()
            context.coordinator.registerTOCProvider()
        }
        context.coordinator.tocItems = tableOfContents

        if context.coordinator.lastHTMLBody != htmlBody {
            context.coordinator.lastHTMLBody = htmlBody
            context.coordinator.lastStyleSignature = styleSignature
            context.coordinator.pendingStyleScript = styleUpdateScript(preservingPosition: false)
            let progress = context.coordinator.progressStore.progress(for: progressKey)
            context.coordinator.pendingInitialRestoreRatio = progress?.textScrollRatio
            context.coordinator.pendingInitialRestoreBlockID = progress?.htmlBlockID
            context.coordinator.pendingInitialRestoreBlockOffset = progress?.htmlBlockOffset
            context.coordinator.didCompleteInitialRestore = false
            nsView.loadHTMLString(htmlDocument(for: htmlBody), baseURL: nil)
            return
        }

        guard context.coordinator.lastStyleSignature != styleSignature else {
            return
        }
        context.coordinator.lastStyleSignature = styleSignature
        nsView.evaluateJavaScript(styleUpdateScript(preservingPosition: true)) { _, _ in
            context.coordinator.refreshChapters()
        }
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "readerNav")
        coordinator.clearBackHandlerIfOwned()
        coordinator.unregisterSearchProvider()
        coordinator.unregisterTOCProvider()
        coordinator.detachWindowResizeObservers()
    }

    private func htmlDocument(for bodyHTML: String) -> String {
        let safeBody = sanitizeForTemplate(bodyHTML)
        return """
        <!doctype html>
        <html>
        <head>
          <meta charset=\"utf-8\" />
          <meta name=\"viewport\" content=\"width=device-width,initial-scale=1,maximum-scale=1\" />
          <style>
            :root { color-scheme: light dark; }
            html, body {
              margin: 0;
              padding: 0;
              background: transparent;
              scrollbar-width: none;
            }
            html::-webkit-scrollbar,
            body::-webkit-scrollbar {
              width: 0 !important;
              height: 0 !important;
              display: none;
            }
            body {
              font-family: \"Songti SC\", STSong, \"SimSun\", serif;
              font-size: var(--reader-font-size, 16px);
              line-height: 1.65;
              color: var(--reader-font-color, #FFFFFF);
              -webkit-text-size-adjust: 100%;
              word-wrap: break-word;
            }
            body::after {
              content: "";
              display: block;
              height: var(--reader-tail, 0px);
            }
            body * {
              font-size: var(--reader-font-size, 16px) !important;
              color: var(--reader-font-color, #FFFFFF);
            }
            p, div, section, article, blockquote, li {
              margin: 0.45em 0;
            }
            img {
              max-width: 100%;
              height: auto;
              display: block;
              margin: 0.8em auto;
            }
            .chapter-break {
              border: none;
              border-top: 1px solid rgba(127,127,127,0.25);
              margin: 1.2em 0;
            }
            mark.reader-search-hit {
              background: rgba(255, 214, 10, 0.55);
              color: inherit;
              border-radius: 4px;
              padding: 0 0.08em;
            }
            mark.reader-search-hit.reader-search-active {
              background: rgba(255, 95, 95, 0.65);
            }
            #reader-footnote-popover {
              position: fixed;
              z-index: 2147483647;
              max-width: min(360px, calc(100vw - 32px));
              max-height: 45vh;
              overflow: auto;
              box-sizing: border-box;
              padding: 12px 14px;
              border: 1px solid rgba(127,127,127,0.32);
              border-radius: 8px;
              background: rgba(246,246,246,0.96);
              color: #111111;
              box-shadow: 0 8px 28px rgba(0,0,0,0.26);
              font-size: calc(var(--reader-font-size, 16px) * 0.92) !important;
              line-height: 1.55;
              backdrop-filter: blur(12px);
              -webkit-backdrop-filter: blur(12px);
            }
            #reader-footnote-popover.reader-dark {
              background: rgba(28,28,30,0.96);
              color: #f5f5f7;
              border-color: rgba(255,255,255,0.22);
            }
          </style>
        </head>
        <body>
          \(safeBody)
        </body>
        </html>
        """
    }

    private func styleUpdateScript(preservingPosition: Bool) -> String {
        let colorHex = fontColor == .white ? "#FFFFFF" : "#000000"
        let size = Int(fontSize.rounded())

        if !preservingPosition {
            return """
            (() => {
              const root = document.documentElement;
              root.style.setProperty('--reader-font-size', '\(size)px');
              root.style.setProperty('--reader-font-color', '\(colorHex)');
            })();
            """
        }

        return """
        (() => {
          const root = document.documentElement;
          if (window.__readerCaptureResizeAnchor) {
            window.__readerCaptureResizeAnchor();
          }
          root.style.setProperty('--reader-font-size', '\(size)px');
          root.style.setProperty('--reader-font-color', '\(colorHex)');
          let attempts = 0;
          const restore = () => {
            const ok = window.__readerRestoreResizeAnchor && window.__readerRestoreResizeAnchor();
            attempts += 1;
            if (attempts < 6) {
              requestAnimationFrame(restore);
            } else {
              window.__readerResizeAnchor = null;
              window.__readerAlignTop?.();
              window.__readerResizeRatioStart = null;
            }
          };
          requestAnimationFrame(restore);
        })();
        """
    }

    private var styleSignature: String {
        let colorHex = fontColor == .white ? "#FFFFFF" : "#000000"
        let size = Int(fontSize.rounded())
        return "\(size)|\(colorHex)"
    }

    private static let positionTrackingScript: String = {
        guard let url = Bundle.main.url(forResource: "Reader", withExtension: "js"),
              let script = try? String(contentsOf: url, encoding: .utf8) else {
            assertionFailure("缺少阅读脚本 Reader.js")
            return ""
        }
        return script
    }()

    private func sanitizeForTemplate(_ html: String) -> String {
        html
            .replacingOccurrences(of: "</script>", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: "<script", with: "<disabled-script", options: [.caseInsensitive])
    }
}
