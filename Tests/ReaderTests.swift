import XCTest
import PDFKit
import JavaScriptCore

final class ReaderTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testTextChaptersUseUTF16Offsets() throws {
        let url = directory.appendingPathComponent("航海.txt")
        let text = "第一章 出海\n🌊\n第二章 白鲸\n"
        try text.write(to: url, atomically: true, encoding: .utf8)
        let book = try TXTImportService().importBook(from: url)
        XCTAssertEqual(book.tableOfContents.map(\.title), ["第一章 出海", "第二章 白鲸"])
        let offset = (text as NSString).range(of: "第二章").location
        XCTAssertTrue(try XCTUnwrap(book.tableOfContents.last).token.hasPrefix("text:\(offset):"))
    }

    func testEPUBMetadataAndChapterAnchors() throws {
        let metadata = """
        <package><metadata>
          <title>远航</title><creator>甲</creator>
          <contributor id="tr">乙</contributor><meta property="role" refines="#tr">trl</meta>
        </metadata></package>
        """
        try metadata.write(to: directory.appendingPathComponent("book.opf"), atomically: true, encoding: .utf8)
        try "<html><body><p>正文</p></body></html>".write(
            to: directory.appendingPathComponent("one.xhtml"), atomically: true, encoding: .utf8)
        let zip = Process()
        zip.currentDirectoryURL = directory
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-q", "book.epub", "book.opf", "one.xhtml"]
        try zip.run()
        zip.waitUntilExit()
        XCTAssertEqual(zip.terminationStatus, 0)
        let book = try EPUBImportService().importBook(from: directory.appendingPathComponent("book.epub"))
        XCTAssertEqual(book.title, "远航")
        XCTAssertEqual(book.author, "甲")
        XCTAssertEqual(book.translator, "乙")
        XCTAssertTrue(try XCTUnwrap(book.richHTMLContent).contains("reader-chapter-0"))
    }

    func testPDFImportAndPageProgress() throws {
        let url = directory.appendingPathComponent("样书.pdf")
        let pdf = PDFDocument()
        pdf.insert(PDFPage(), at: 0)
        pdf.documentAttributes = [PDFDocumentAttribute.titleAttribute: "航海日志"]
        XCTAssertTrue(pdf.write(to: url))
        XCTAssertEqual(try PDFImportService().importBook(from: url).title, "航海日志")
        XCTAssertEqual(BookReadingProgress(pdfPageIndex: 2, pdfPageCount: 4).fraction(originalPDF: true), 0.75)
        XCTAssertNil(BookReadingProgress(pdfPageIndex: 0, pdfPageCount: 0).fraction(originalPDF: true))
    }

    func testOfflineBooksAndCustomMetadataSurviveReload() throws {
        let catalog = LibraryCatalogStore(directory: directory)
        let path = directory.appendingPathComponent("offline.txt").path
        catalog.save([PersistedBookEntry(title: "原名", author: nil, translator: nil,
                                         usesCustomMetadata: false, sourcePath: path, formatRawValue: "txt")])
        let epub = EPUBImportService()
        let library = LibraryViewModel(txtImportService: TXTImportService(), pdfImportService: PDFImportService(),
            epubImportService: epub, calibreEBookImportService: CalibreEBookImportService(epubImportService: epub),
            catalogStore: catalog)
        let book = try XCTUnwrap(library.books.first)
        library.updateMetadata(for: book, title: " 修改后 ", author: "甲", translator: "乙")
        let entry = try XCTUnwrap(LibraryCatalogStore(directory: directory).load().first)
        XCTAssertEqual(entry.title, "修改后")
        XCTAssertEqual(entry.translator, "乙")
        XCTAssertEqual(entry.usesCustomMetadata, true)
        library.removeBookFromLibrary(book)
        XCTAssertTrue(catalog.load().isEmpty)
    }

    func testLegacyProgressAndSeparatePDFModes() throws {
        let json = #"{"book":{"textScrollRatio":0.4,"textCharacterIndex":21}}"#
        try Data(json.utf8).write(to: directory.appendingPathComponent("reading_progress.json"))
        let store = ReadingProgressStore(directory: directory)
        store.recordOpening("book")
        store.savePDFPageIndex(3, pageCount: 4, for: "book")
        let saved = try XCTUnwrap(ReadingProgressStore(directory: directory).progress(for: "book"))
        XCTAssertEqual(saved.fraction(originalPDF: false), 0.4)
        XCTAssertEqual(saved.textCharacterIndex, 21)
        XCTAssertEqual(saved.fraction(originalPDF: true), 1)
        XCTAssertNotNil(saved.lastOpened)
    }

    func testNotesAreIsolatedAndNeverDeleteOriginal() throws {
        let file = directory.appendingPathComponent("note.png")
        try Data([1, 2]).write(to: file)
        let store = ImageNoteStore(directory: directory)
        try store.update([file.path, file.path], for: "first")
        try store.update([file.path], for: "second")
        XCTAssertEqual(store.paths(for: "first"), [file.path])
        try store.update([], for: "first")
        let restored = ImageNoteStore(directory: directory)
        XCTAssertTrue(restored.paths(for: "first").isEmpty)
        XCTAssertEqual(restored.paths(for: "second"), [file.path])
        XCTAssertEqual(try Data(contentsOf: file), Data([1, 2]))
    }

    func testNavigationKeepsActiveReaderAndRecordsBeforeSeeking() {
        let manager = ReadingNavigationManager.shared
        let owner = NSObject()
        defer { manager.clear(owner: owner) }
        var events: [String] = []
        manager.register(owner: owner, seek: { events.append(String($0)) }, refresh: {},
                         pushCurrentPositionAction: { events.append("save") }, goBackAction: {}, canGoBack: false)
        manager.clear(owner: NSObject())
        manager.seek(to: 2)
        XCTAssertEqual(events, ["save", "1.0"])
    }

    func testBundledReaderScriptParses() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Reader", withExtension: "js"))
        let script = try String(contentsOf: url, encoding: .utf8)
        let context = try XCTUnwrap(JSContext())
        context.objectForKeyedSubscript("Function")?.construct(withArguments: [script])
        XCTAssertNil(context.exception)
        XCTAssertTrue(script.contains("window.__readerPage"))
    }
}
