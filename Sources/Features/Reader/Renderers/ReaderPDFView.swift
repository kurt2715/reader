import SwiftUI
import PDFKit

struct ReaderPDFView: NSViewRepresentable {
    let url: URL
    let progressKey: String
    let tableOfContents: [BookTOCItem]

    final class Coordinator: NSObject {
        let navigationManager = ReadingNavigationManager.shared
        let searchManager = ReadingSearchManager.shared
        let tocManager = ReadingTOCManager.shared
        var activeSecurityURL: URL?
        let progressStore = ReadingProgressStore.shared
        weak var pdfView: PDFView?
        var progressKey: String = ""
        var pendingRestorePageIndex: Int?
        var didRestoreInitialPage = false
        var pageStack: [Int] = []
        var searchSelections: [PDFSelection] = []
        var searchOwnerID: String = ""
        var tocOwnerID: String = ""
        var tocItems: [BookTOCItem] = []

        @objc func onPDFPageChanged(_ notification: Notification) {
            guard didRestoreInitialPage else { return }
            guard let pdfView = notification.object as? PDFView else { return }
            guard let document = pdfView.document, let currentPage = pdfView.currentPage else { return }
            let index = document.index(for: currentPage)
            progressStore.savePDFPageIndex(index, pageCount: document.pageCount, for: progressKey)
        }

        func preparePendingRestore() {
            pendingRestorePageIndex = progressStore.progress(for: progressKey)?.pdfPageIndex
            didRestoreInitialPage = false
        }

        func restorePageIfAvailable() {
            guard let pageIndex = pendingRestorePageIndex else {
                didRestoreInitialPage = true
                return
            }
            guard let pdfView, let document = pdfView.document else { return }
            let safeIndex = min(max(pageIndex, 0), max(document.pageCount - 1, 0))
            guard let page = document.page(at: safeIndex) else { return }
            pdfView.go(to: page)
            pendingRestorePageIndex = nil
            didRestoreInitialPage = true
        }

        func saveCurrentPageIfAvailable() {
            guard let pdfView, let document = pdfView.document, let currentPage = pdfView.currentPage else { return }
            let index = document.index(for: currentPage)
            progressStore.savePDFPageIndex(index, pageCount: document.pageCount, for: progressKey)
        }

        func seek(to fraction: Double) {
            guard let document = pdfView?.document, document.pageCount > 0 else { return }
            let index = Int((fraction * Double(document.pageCount - 1)).rounded())
            if let page = document.page(at: index) { pdfView?.go(to: page) }
            saveCurrentPageIfAvailable()
        }

        func refreshChapters() {
            guard let count = pdfView?.document?.pageCount else { return }
            let stops = tocItems.flatMap(\.flattened).compactMap { item -> ChapterStop? in
                guard let index = item.pdfIndex else { return nil }
                return ChapterStop(fraction: Double(index) / Double(max(1, count - 1)), title: item.title)
            }
            navigationManager.setChapters(stops, owner: self)
        }

        func registerNavigationAndSearch() {
            searchOwnerID = "pdf:\(progressKey)"
            tocOwnerID = "toc:pdf:\(progressKey)"
            navigationManager.register(
                owner: self,
                seek: { [weak self] in self?.seek(to: $0) },
                refresh: { [weak self] in self?.refreshChapters() },
                pushCurrentPositionAction: { [weak self] in
                    self?.pushCurrentPage()
                },
                goBackAction: { [weak self] in
                    self?.goBackPage()
                },
                canGoBack: !pageStack.isEmpty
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
                    items: { [weak self] in
                        self?.tocItems ?? []
                    },
                    activate: { [weak self] token in
                        self?.jumpToTOCToken(token)
                    }
                )
            )
        }

        func unregisterNavigationAndSearch() {
            navigationManager.clear(owner: self)
            if !searchOwnerID.isEmpty {
                searchManager.unregister(owner: searchOwnerID)
            }
            if !tocOwnerID.isEmpty {
                tocManager.unregister(owner: tocOwnerID)
            }
        }

        func pushCurrentPage() {
            guard let pdfView, let document = pdfView.document, let page = pdfView.currentPage else { return }
            pageStack.append(document.index(for: page))
            navigationManager.updateCanGoBack(!pageStack.isEmpty)
        }

        func goBackPage() {
            guard let target = pageStack.popLast(),
                  let pdfView,
                  let document = pdfView.document,
                  let page = document.page(at: min(max(target, 0), max(document.pageCount - 1, 0))) else {
                navigationManager.updateCanGoBack(false)
                return
            }
            pdfView.go(to: page)
            navigationManager.updateCanGoBack(!pageStack.isEmpty)
        }

        func page(by direction: Int) {
            guard let pdfView,
                  let document = pdfView.document,
                  let currentPage = pdfView.currentPage else {
                return
            }
            let currentIndex = document.index(for: currentPage)
            let targetIndex = min(max(currentIndex + direction, 0), max(document.pageCount - 1, 0))
            guard targetIndex != currentIndex, let targetPage = document.page(at: targetIndex) else { return }
            pdfView.go(to: targetPage)
            progressStore.savePDFPageIndex(targetIndex, pageCount: document.pageCount, for: progressKey)
        }

        func search(query: String) -> [ReaderSearchResult] {
            guard let document = pdfView?.document else { return [] }
            let selections = document.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
            searchSelections = Array(selections.prefix(200))
            return searchSelections.enumerated().map { index, selection in
                let pageNumber = selection.pages.first.flatMap { document.index(for: $0) + 1 } ?? 0
                let excerpt = (selection.string ?? query)
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let token = "\(index)"
                return ReaderSearchResult(
                    id: token,
                    token: token,
                    excerpt: excerpt.isEmpty ? query : excerpt,
                    detail: pageNumber > 0 ? "第 \(pageNumber) 页" : "PDF 匹配"
                )
            }
        }

        func jumpToSearchToken(_ token: String) {
            guard let index = Int(token),
                  index >= 0,
                  index < searchSelections.count,
                  let pdfView else {
                return
            }
            let selection = searchSelections[index]
            pushCurrentPage()
            pdfView.go(to: selection)
            pdfView.setCurrentSelection(selection, animate: true)
        }

        func jumpToTOCToken(_ token: String) {
            guard token.hasPrefix("pdf-page:"),
                  let pageIndex = Int(token.replacingOccurrences(of: "pdf-page:", with: "")),
                  let pdfView,
                  let document = pdfView.document,
                  let page = document.page(at: min(max(pageIndex, 0), max(document.pageCount - 1, 0))) else {
                return
            }
            pushCurrentPage()
            pdfView.go(to: page)
        }

    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class PagingPDFView: PDFView {
        weak var readerCoordinator: Coordinator?

        override func keyDown(with event: NSEvent) {
            switch event.specialKey {
            case .leftArrow:
                readerCoordinator?.page(by: -1)
            case .rightArrow:
                readerCoordinator?.page(by: 1)
            default:
                super.keyDown(with: event)
            }
        }
    }

    func makeNSView(context: Context) -> PDFView {
        let pdfView = PagingPDFView(frame: .zero)
        pdfView.readerCoordinator = context.coordinator
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.backgroundColor = .clear
        hideScrollers(in: pdfView)
        context.coordinator.pdfView = pdfView
        context.coordinator.progressKey = progressKey
        context.coordinator.searchOwnerID = "pdf:\(progressKey)"
        context.coordinator.tocOwnerID = "toc:pdf:\(progressKey)"
        context.coordinator.tocItems = tableOfContents
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.onPDFPageChanged(_:)),
            name: Notification.Name.PDFViewPageChanged,
            object: pdfView
        )

        loadDocument(into: pdfView, context: context)
        DispatchQueue.main.async { context.coordinator.registerNavigationAndSearch() }
        return pdfView
    }

    func updateNSView(_ nsView: PDFView, context: Context) {
        hideScrollers(in: nsView)
        context.coordinator.progressKey = progressKey
        if context.coordinator.searchOwnerID != "pdf:\(progressKey)" {
            context.coordinator.unregisterNavigationAndSearch()
            context.coordinator.searchOwnerID = "pdf:\(progressKey)"
            context.coordinator.tocOwnerID = "toc:pdf:\(progressKey)"
            context.coordinator.registerNavigationAndSearch()
        }
        context.coordinator.tocItems = tableOfContents
        if !context.coordinator.didRestoreInitialPage && context.coordinator.pendingRestorePageIndex == nil {
            context.coordinator.preparePendingRestore()
        }
        guard nsView.document?.documentURL != url || nsView.document == nil else {
            return
        }

        loadDocument(into: nsView, context: context)
    }

    static func dismantleNSView(_ nsView: PDFView, coordinator: Coordinator) {
        coordinator.saveCurrentPageIfAvailable()
        NotificationCenter.default.removeObserver(
            coordinator,
            name: Notification.Name.PDFViewPageChanged,
            object: nsView
        )

        if let activeURL = coordinator.activeSecurityURL {
            activeURL.stopAccessingSecurityScopedResource()
            coordinator.activeSecurityURL = nil
        }
        nsView.document = nil
        coordinator.pdfView = nil
        coordinator.unregisterNavigationAndSearch()
    }

    private func loadDocument(into pdfView: PDFView, context: Context) {
        context.coordinator.saveCurrentPageIfAvailable()
        if let activeURL = context.coordinator.activeSecurityURL {
            activeURL.stopAccessingSecurityScopedResource()
            context.coordinator.activeSecurityURL = nil
        }

        if url.startAccessingSecurityScopedResource() {
            context.coordinator.activeSecurityURL = url
        }

        context.coordinator.preparePendingRestore()
        pdfView.document = PDFDocument(url: url)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            hideScrollers(in: pdfView)
            context.coordinator.restorePageIfAvailable()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            hideScrollers(in: pdfView)
            context.coordinator.restorePageIfAvailable()
            context.coordinator.saveCurrentPageIfAvailable()
        }
    }

    private func hideScrollers(in view: NSView) {
        if let scrollView = view as? NSScrollView {
            scrollView.hasVerticalScroller = false
            scrollView.hasHorizontalScroller = false
            scrollView.autohidesScrollers = true
        }
        view.subviews.forEach { hideScrollers(in: $0) }
    }
}
