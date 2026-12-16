import Foundation
import Combine

struct BookReadingProgress: Codable {
    var textScrollRatio: Double?
    var textCharacterIndex: Int?
    var htmlBlockID: String?
    var htmlBlockOffset: Double?
    var pdfPageIndex: Int?
    var pdfPageCount: Int?
    var lastOpened: Date?

    func fraction(originalPDF: Bool) -> Double? {
        if originalPDF {
            guard let index = pdfPageIndex, let count = pdfPageCount, count > 0 else { return nil }
            return min(1, (Double(index) + 1) / Double(count))
        }
        return textScrollRatio
    }
}

final class ReadingProgressStore: ObservableObject {
    static let shared = ReadingProgressStore()

    private let fileURL: URL
    @Published private var cache: [String: BookReadingProgress] = [:]

    init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("Reader")) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("reading_progress.json")

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: BookReadingProgress].self, from: data) {
            cache = decoded
        }
    }

    func progress(for sourcePath: String) -> BookReadingProgress? {
        cache[sourcePath]
    }

    func recordOpening(_ path: String) {
        cache[path, default: BookReadingProgress()].lastOpened = Date()
        flush()
    }

    func saveTextPosition(ratio: Double, characterIndex: Int?, for sourcePath: String) {
        var progress = cache[sourcePath] ?? BookReadingProgress()
        progress.textScrollRatio = min(max(ratio, 0), 1)
        progress.textCharacterIndex = characterIndex.map { max($0, 0) }
        cache[sourcePath] = progress
        flush()
    }

    func saveHTMLPosition(ratio: Double, blockID: String?, blockOffset: Double?, for sourcePath: String) {
        var progress = cache[sourcePath] ?? BookReadingProgress()
        progress.textScrollRatio = min(max(ratio, 0), 1)
        progress.htmlBlockID = blockID
        progress.htmlBlockOffset = blockOffset
        cache[sourcePath] = progress
        flush()
    }

    func savePDFPageIndex(_ pageIndex: Int, pageCount: Int, for sourcePath: String) {
        var progress = cache[sourcePath] ?? BookReadingProgress()
        progress.pdfPageIndex = max(pageIndex, 0)
        progress.pdfPageCount = pageCount
        cache[sourcePath] = progress
        flush()
    }

    private func flush() {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
