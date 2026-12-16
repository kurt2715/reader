import AppKit
import PDFKit
import SwiftUI

struct ReaderView: View {
    @EnvironmentObject private var windowManager: WindowManager

    let book: Book

    @State private var extractedPDFText: String = ""
    @State private var textTOC: [BookTOCItem] = []
    @State private var isExtractingPDFText = false
    @State private var pdfTextErrorMessage: String?

    var body: some View {
        Group {
            switch book.format {
            case .txt:
                textReaderView(text: book.textContent ?? "")
            case .epub, .mobi, .azw3:
                ebookReaderView
            case .pdf:
                pdfReaderView
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
        .onAppear {
            resetPDFTextStateForCurrentBook()
            startExtractingPDFTextIfNeeded()
        }
        .onChange(of: book.id) { _, _ in
            resetPDFTextStateForCurrentBook()
            startExtractingPDFTextIfNeeded()
        }
        .onChange(of: windowManager.preferences.pdfReadingMode) { _, _ in
            startExtractingPDFTextIfNeeded()
        }
    }

    @ViewBuilder
    private func textReaderView(text: String) -> some View {
        ReaderTextView(
            text: text,
            fontSize: windowManager.preferences.fontSize,
            fontColor: windowManager.preferences.fontColor,
            progressKey: progressKey,
            tableOfContents: book.format == .pdf ? textTOC : book.tableOfContents
        )
    }

    @ViewBuilder
    private var ebookReaderView: some View {
        if let richHTML = book.richHTMLContent, !richHTML.isEmpty {
            ReaderHTMLView(
                htmlBody: richHTML,
                fontSize: windowManager.preferences.fontSize,
                fontColor: windowManager.preferences.fontColor,
                progressKey: progressKey,
                tableOfContents: book.tableOfContents
            )
        } else {
            textReaderView(text: book.textContent ?? "")
        }
    }

    @ViewBuilder
    private var pdfReaderView: some View {
        switch windowManager.preferences.pdfReadingMode {
        case .original:
            ReaderPDFView(url: book.sourceURL, progressKey: progressKey, tableOfContents: book.tableOfContents)
        case .reflowedText:
            if isExtractingPDFText {
                ProgressView("正在提取 PDF 文字…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let pdfTextErrorMessage {
                Text(pdfTextErrorMessage)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if extractedPDFText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("未找到可选文字，请切换到 PDF 原版排版。")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                textReaderView(text: extractedPDFText)
            }
        }
    }

    private func resetPDFTextStateForCurrentBook() {
        guard book.format == .pdf else { return }
        extractedPDFText = ""
        textTOC = []
        pdfTextErrorMessage = nil
        isExtractingPDFText = false
    }

    private func startExtractingPDFTextIfNeeded() {
        guard book.format == .pdf else { return }
        guard windowManager.preferences.pdfReadingMode == .reflowedText else { return }
        guard !isExtractingPDFText else { return }
        guard extractedPDFText.isEmpty else { return }
        guard pdfTextErrorMessage == nil else { return }

        isExtractingPDFText = true
        let url = book.sourceURL

        DispatchQueue.global(qos: .userInitiated).async {
            let result = extractPDFText(from: url)

            DispatchQueue.main.async {
                self.isExtractingPDFText = false
                switch result {
                case let .success((text, items)):
                    self.textTOC = items
                    self.extractedPDFText = text
                case let .failure(error):
                    self.pdfTextErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func extractPDFText(from url: URL) -> Result<(String, [BookTOCItem]), Error> {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        guard let document = PDFDocument(url: url) else {
            return .failure(PDFImportError.unreadableFile(url))
        }

        var text = ""
        var offsets: [Int] = []
        var offset = 0
        for index in 0..<document.pageCount {
            offsets.append(offset)
            let page = (document.page(at: index)?.string ?? "") + "\n"
            text += page
            offset += page.utf16.count
        }
        func convert(_ item: BookTOCItem) -> BookTOCItem? {
            guard let page = item.pdfIndex, offsets.indices.contains(page) else { return nil }
            return BookTOCItem(id: item.id, title: item.title, token: "text:\(offsets[page]):1",
                               children: item.children.compactMap(convert))
        }
        return .success((text, book.tableOfContents.compactMap(convert)))
    }

    private var progressKey: String {
        book.sourceURL.path
    }
}
