import SwiftUI
import AppKit

struct ReaderTextView: NSViewRepresentable {
    let text: String
    let fontSize: Double
    let fontColor: ReaderFontColor
    let progressKey: String
    let tableOfContents: [BookTOCItem]

    final class Coordinator: NSObject {
        let navigationManager = ReadingNavigationManager.shared
        let searchManager = ReadingSearchManager.shared
        let progressStore = ReadingProgressStore.shared
        let tocManager = ReadingTOCManager.shared
        let progressKey: String
        let tableOfContents: [BookTOCItem]
        weak var scrollView: NSScrollView?
        weak var textView: NSTextView?
        weak var observedWindow: NSWindow?
        var didRestore = false
        var restoreAttempts = 0
        var visualAnchor: TextVisualAnchor?
        var isRestoringVisualPosition = false
        var positionStack: [Double] = []
        var searchOwnerID: String
        var tocOwnerID: String
        var appliedTextStyleSignature: String?

        struct TextVisualAnchor {
            let characterIndex: Int
        }

        init(progressKey: String, tableOfContents: [BookTOCItem]) {
            self.progressKey = progressKey
            self.tableOfContents = tableOfContents
            self.searchOwnerID = "text:\(progressKey)"
            self.tocOwnerID = "toc:text:\(progressKey)"
        }

        @objc func onBoundsDidChange(_ notification: Notification) {
            guard !isRestoringVisualPosition else { return }
            if visualAnchor != nil {
                restoreVisualPositionFromAnchor()
                return
            }
            guard didRestore else { return }
            guard let scrollView, let documentView = scrollView.documentView else { return }
            let maxY = max(0, documentView.bounds.height - scrollView.contentView.bounds.height)
            guard maxY > 0 else { return }
            let ratio = scrollView.contentView.bounds.origin.y / maxY
            progressStore.saveTextPosition(ratio: ratio, characterIndex: currentTopCharacterIndex(), for: progressKey)
        }

        func restorePositionIfNeeded() {
            guard !didRestore else { return }
            guard let progress = progressStore.progress(for: progressKey) else {
                didRestore = true
                return
            }
            guard let scrollView, let documentView = scrollView.documentView else { return }

            if let textContainer = textView?.textContainer {
                textView?.layoutManager?.ensureLayout(for: textContainer)
            }
            let maxY = max(0, documentView.bounds.height - scrollView.contentView.bounds.height)
            if maxY <= 0 && restoreAttempts < 8 {
                restoreAttempts += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                    self?.restorePositionIfNeeded()
                }
                return
            }

            if let characterIndex = progress.textCharacterIndex {
                visualAnchor = TextVisualAnchor(characterIndex: characterIndex)
                restoreVisualPositionFromAnchor(clearAnchor: true)
            } else if let ratio = progress.textScrollRatio {
                seek(to: ratio)
            }
            didRestore = true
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
            captureVisualPositionAnchor()
        }

        @objc func onWindowDidEndLiveResize(_ notification: Notification) {
            guard notification.object as? NSWindow === observedWindow else { return }
            restoreVisualPositionFromAnchor(clearAnchor: true)
        }

        func preserveVisualPosition(_ changes: () -> Void) {
            captureVisualPositionAnchor()
            changes()
            restoreVisualPositionFromAnchor(clearAnchor: true)
        }

        func captureVisualPositionAnchor() {
            guard didRestore else { return }
            guard let scrollView, let textView, let layoutManager = textView.layoutManager, let textContainer = textView.textContainer else { return }
            layoutManager.ensureLayout(for: textContainer)
            let visibleRect = scrollView.contentView.bounds
            let anchorPointInTextView = NSPoint(x: visibleRect.minX, y: visibleRect.minY + 8)
            let containerPoint = NSPoint(
                x: anchorPointInTextView.x - textView.textContainerOrigin.x,
                y: anchorPointInTextView.y - textView.textContainerOrigin.y
            )
            guard layoutManager.numberOfGlyphs > 0 else { return }
            let glyphIndex = min(
                layoutManager.glyphIndex(for: containerPoint, in: textContainer),
                max(layoutManager.numberOfGlyphs - 1, 0)
            )
            let characterIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
            visualAnchor = TextVisualAnchor(characterIndex: characterIndex)
        }

        func restoreVisualPositionFromAnchor(clearAnchor: Bool = false) {
            guard let anchor = visualAnchor else { return }
            guard let textView, let layoutManager = textView.layoutManager, let textContainer = textView.textContainer else { return }
            guard !textView.string.isEmpty else { return }
            layoutManager.ensureLayout(for: textContainer)
            guard layoutManager.numberOfGlyphs > 0 else { return }

            let safeCharacterIndex = min(max(anchor.characterIndex, 0), max((textView.string as NSString).length - 1, 0))
            let glyphIndex = min(
                layoutManager.glyphIndexForCharacter(at: safeCharacterIndex),
                max(layoutManager.numberOfGlyphs - 1, 0)
            )
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            let lineY = lineRect.minY + textView.textContainerOrigin.y
            isRestoringVisualPosition = true
            scrollToLine(lineRect.minY == 0 ? 0 : lineY)
            isRestoringVisualPosition = false
            saveCurrentScrollRatio()

            if clearAnchor {
                visualAnchor = nil
            }
        }

        func saveCurrentScrollRatio() {
            guard didRestore else { return }
            guard let scrollView, let documentView = scrollView.documentView else { return }
            let maxY = max(0, documentView.bounds.height - scrollView.contentView.bounds.height)
            guard maxY > 0 else { return }
            let ratio = scrollView.contentView.bounds.origin.y / maxY
            progressStore.saveTextPosition(ratio: ratio, characterIndex: currentTopCharacterIndex(), for: progressKey)
        }

        // Keep the last page aligned even when it contains only a few lines.
        private func scrollToLine(_ y: CGFloat) {
            guard let scrollView, let textView else { return }
            let clip = scrollView.contentView
            let target = max(0, floor(y))
            scrollView.contentInsets.bottom = max(0, target + clip.bounds.height - textView.bounds.height)
            clip.scroll(to: NSPoint(x: 0, y: target))
            scrollView.reflectScrolledClipView(clip)
        }

        func page(by direction: Int) {
            guard let scrollView, let textView, let layout = textView.layoutManager,
                  let container = textView.textContainer else { return }
            let visible = scrollView.contentView.bounds
            let origin = textView.textContainerOrigin
            let top = visible.minY - origin.y
            let bottom = visible.maxY - origin.y
            layout.ensureLayout(for: container)
            let count = layout.numberOfGlyphs
            guard count > 0 else { return }

            func line(at y: CGFloat) -> (rect: NSRect, range: NSRange) {
                let index = layout.glyphIndex(for: NSPoint(x: 0, y: max(0, y)), in: container)
                var range = NSRange()
                let rect = layout.lineFragmentRect(forGlyphAt: min(index, count - 1), effectiveRange: &range)
                return (rect, range)
            }

            let first = line(at: top + 0.5)
            var target = first.rect.minY
            if direction > 0 {
                let last = line(at: bottom - 0.5)
                if last.rect.maxY <= bottom && NSMaxRange(last.range) == count { return }
                target = last.rect.minY
                if last.rect.maxY > bottom && last.range.location > 0 {
                    target = layout.lineFragmentRect(forGlyphAt: last.range.location - 1, effectiveRange: nil).minY
                }
                // A very short window may only fit one line.
                if target <= top + 1 {
                    guard NSMaxRange(first.range) < count else { return }
                    target = layout.lineFragmentRect(forGlyphAt: NSMaxRange(first.range), effectiveRange: nil).minY
                }
            } else {
                let limit = first.rect.maxY - visible.height
                let candidate = line(at: limit)
                target = candidate.rect.minY < limit ? candidate.rect.maxY : candidate.rect.minY
                if target >= first.rect.minY && first.range.location > 0 {
                    target = layout.lineFragmentRect(forGlyphAt: first.range.location - 1, effectiveRange: nil).minY
                }
            }
            scrollToLine(target == 0 ? 0 : target + origin.y)
            saveCurrentScrollRatio()
        }

        private func currentTopCharacterIndex() -> Int? {
            guard let scrollView, let textView, let layoutManager = textView.layoutManager, let textContainer = textView.textContainer else { return nil }
            layoutManager.ensureLayout(for: textContainer)
            guard layoutManager.numberOfGlyphs > 0 else { return nil }
            let visibleRect = scrollView.contentView.bounds
            let anchorPointInTextView = NSPoint(x: visibleRect.minX, y: visibleRect.minY + 8)
            let containerPoint = NSPoint(
                x: anchorPointInTextView.x - textView.textContainerOrigin.x,
                y: anchorPointInTextView.y - textView.textContainerOrigin.y
            )
            let glyphIndex = min(
                layoutManager.glyphIndex(for: containerPoint, in: textContainer),
                max(layoutManager.numberOfGlyphs - 1, 0)
            )
            return layoutManager.characterIndexForGlyph(at: glyphIndex)
        }

        func seek(to ratio: Double) {
            guard let scrollView, let textView, let layout = textView.layoutManager,
                  let container = textView.textContainer, layout.numberOfGlyphs > 0 else { return }
            let maxY = max(0, textView.bounds.height - scrollView.contentView.bounds.height)
            let y = ratio * maxY
            let point = NSPoint(x: 0, y: max(0, y - textView.textContainerOrigin.y))
            let index = min(layout.glyphIndex(for: point, in: container), layout.numberOfGlyphs - 1)
            let line = layout.lineFragmentRect(forGlyphAt: index, effectiveRange: nil)
            let top = ratio >= 1 && maxY > 0 && line.minY + textView.textContainerOrigin.y < maxY
                ? line.maxY : line.minY
            scrollToLine(top == 0 ? 0 : top + textView.textContainerOrigin.y)
            saveCurrentScrollRatio()
        }

        func refreshChapters() {
            guard let scrollView, let textView, let layout = textView.layoutManager else { return }
            let maxY = max(1, textView.bounds.height - scrollView.contentView.bounds.height)
            let length = (textView.string as NSString).length
            let stops = tableOfContents.flatMap(\.flattened).compactMap { item -> ChapterStop? in
                let parts = item.token.split(separator: ":")
                guard parts.count >= 2, parts[0] == "text", let offset = Int(parts[1]),
                      (0..<length).contains(offset) else { return nil }
                let glyph = layout.glyphIndexForCharacter(at: offset)
                let y = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
                return ChapterStop(fraction: y == 0 ? 0 : (y + textView.textContainerOrigin.y) / maxY, title: item.title)
            }
            navigationManager.setChapters(stops, owner: self)
        }

        func registerNavigationAndSearch() {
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
                canGoBack: !positionStack.isEmpty
            )

            searchManager.register(
                owner: searchOwnerID,
                provider: ReaderSearchProvider(
                    search: { [weak self] query, completion in
                        completion(self?.search(query: query) ?? [])
                    },
                    activate: { [weak self] token in
                        self?.jumpToSearchToken(token)
                    }
                )
            )

            tocManager.register(
                owner: tocOwnerID,
                provider: ReaderTOCProvider(
                    items: { [weak self] in self?.tableOfContents ?? [] },
                    activate: { [weak self] token in
                        self?.jumpToTOCToken(token)
                    }
                )
            )
        }

        func unregisterNavigationAndSearch() {
            navigationManager.clear(owner: self)
            searchManager.unregister(owner: searchOwnerID)
            tocManager.unregister(owner: tocOwnerID)
        }

        func pushCurrentPosition() {
            guard let ratio = currentScrollRatio() else { return }
            positionStack.append(ratio)
            navigationManager.updateCanGoBack(!positionStack.isEmpty)
        }

        func goBackToPreviousPosition() {
            guard let ratio = positionStack.popLast() else { return }
            seek(to: ratio)
            navigationManager.updateCanGoBack(!positionStack.isEmpty)
        }

        private func currentScrollRatio() -> Double? {
            guard let scrollView, let documentView = scrollView.documentView else { return nil }
            let maxY = max(0, documentView.bounds.height - scrollView.contentView.bounds.height)
            if maxY <= 0 { return 0 }
            return scrollView.contentView.bounds.origin.y / maxY
        }

        private func search(query: String) -> [ReaderSearchResult] {
            guard let textView else { return [] }
            let content = textView.string
            guard !content.isEmpty else { return [] }

            let nsContent = content as NSString
            let nsQuery = query as NSString
            let limit = 200
            var results: [ReaderSearchResult] = []
            var searchRange = NSRange(location: 0, length: nsContent.length)

            while searchRange.length > 0 && results.count < limit {
                let found = nsContent.range(of: query, options: [.caseInsensitive], range: searchRange)
                if found.location == NSNotFound { break }

                let excerptStart = max(0, found.location - 20)
                let excerptEnd = min(nsContent.length, found.location + found.length + 20)
                let excerptRange = NSRange(location: excerptStart, length: excerptEnd - excerptStart)
                let rawExcerpt = nsContent.substring(with: excerptRange)
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let excerpt = rawExcerpt.isEmpty ? nsQuery as String : rawExcerpt
                let token = "\(found.location):\(found.length)"

                results.append(ReaderSearchResult(
                    id: token,
                    token: token,
                    excerpt: excerpt,
                    detail: "偏移 \(found.location)"
                ))

                let nextLocation = found.location + max(found.length, 1)
                if nextLocation >= nsContent.length { break }
                searchRange = NSRange(location: nextLocation, length: nsContent.length - nextLocation)
            }

            return results
        }

        private func jumpToSearchToken(_ token: String) {
            guard let textView else { return }
            let parts = token.split(separator: ":", maxSplits: 1)
            guard parts.count == 2,
                  let location = Int(parts[0]),
                  let length = Int(parts[1]) else {
                return
            }
            let nsContent = textView.string as NSString
            guard location >= 0, length > 0, location + length <= nsContent.length else { return }
            let range = NSRange(location: location, length: length)
            pushCurrentPosition()
            visualAnchor = TextVisualAnchor(characterIndex: location)
            restoreVisualPositionFromAnchor(clearAnchor: true)
            textView.setSelectedRange(range)
        }

        private func jumpToTOCToken(_ token: String) {
            guard token.hasPrefix("text:") else { return }
            let parts = token.split(separator: ":")
            guard parts.count >= 3,
                  let location = Int(parts[1]),
                  let length = Int(parts[2]),
                  let textView else { return }
            let nsContent = textView.string as NSString
            guard location >= 0, location < nsContent.length else { return }
            let safeLength = max(1, min(length, nsContent.length - location))
            let range = NSRange(location: location, length: safeLength)
            pushCurrentPosition()
            visualAnchor = TextVisualAnchor(characterIndex: location)
            restoreVisualPositionFromAnchor(clearAnchor: true)
            textView.setSelectedRange(range)
        }

    }

    func makeCoordinator() -> Coordinator {
        Coordinator(progressKey: progressKey, tableOfContents: tableOfContents)
    }

    final class PagingTextView: NSTextView {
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

    func makeNSView(context: Context) -> NSScrollView {
        let textView = PagingTextView(frame: .zero)
        textView.readerCoordinator = context.coordinator
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textColor = nsColor(for: fontColor)
        textView.isRichText = false
        textView.allowsUndo = false
        textView.textContainerInset = NSSize(width: 0, height: 8)
        textView.textContainer?.widthTracksTextView = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.string = text
        applyTextStyle(to: textView)
        context.coordinator.appliedTextStyleSignature = textStyleSignature

        let scrollView = NSScrollView(frame: .zero)
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.documentView = textView
        scrollView.contentView.postsBoundsChangedNotifications = true
        context.coordinator.scrollView = scrollView
        context.coordinator.textView = textView
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.onBoundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )

        DispatchQueue.main.async {
            context.coordinator.restorePositionIfNeeded()
            context.coordinator.registerNavigationAndSearch()
            context.coordinator.attachWindowResizeObserversIfNeeded(for: scrollView)
        }
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.attachWindowResizeObserversIfNeeded(for: nsView)
        guard let textView = nsView.documentView as? NSTextView else { return }
        if textView.string != text {
            context.coordinator.preserveVisualPosition {
                textView.string = text
                applyTextStyle(to: textView)
                context.coordinator.appliedTextStyleSignature = textStyleSignature
            }
        }

        if context.coordinator.appliedTextStyleSignature != textStyleSignature {
            context.coordinator.preserveVisualPosition {
                applyTextStyle(to: textView)
                context.coordinator.appliedTextStyleSignature = textStyleSignature
            }
            DispatchQueue.main.async { context.coordinator.refreshChapters() }
        }

        DispatchQueue.main.async {
            context.coordinator.restorePositionIfNeeded()
        }
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(
            coordinator,
            name: NSView.boundsDidChangeNotification,
            object: nsView.contentView
        )
        coordinator.detachWindowResizeObservers()
        coordinator.unregisterNavigationAndSearch()
    }

    private func nsColor(for color: ReaderFontColor) -> NSColor {
        switch color {
        case .white:
            return .white
        case .black:
            return .black
        }
    }

    private func readerFont(ofSize size: Double) -> NSFont {
        NSFont(name: "Songti SC", size: size)
            ?? NSFont(name: "STSong", size: size)
            ?? NSFont.systemFont(ofSize: size)
    }

    private var textStyleSignature: String {
        "\(Int(fontSize.rounded()))|\(fontColor.rawValue)"
    }

    private func applyTextStyle(to textView: NSTextView) {
        let font = readerFont(ofSize: fontSize)
        let color = nsColor(for: fontColor)
        textView.font = font
        textView.textColor = color
        textView.typingAttributes = [
            .font: font,
            .foregroundColor: color
        ]

        let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
        guard fullRange.length > 0 else { return }
        textView.textStorage?.beginEditing()
        textView.textStorage?.addAttributes(
            [
                .font: font,
                .foregroundColor: color
            ],
            range: fullRange
        )
        textView.textStorage?.endEditing()
    }
}
