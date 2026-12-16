import Foundation

enum CalibreEBookImportError: LocalizedError {
    case unsupportedFormat(BookFormat)
    case calibreNotInstalled
    case conversionFailed(String)
    case emptyOutput(URL)

    var errorDescription: String? {
        switch self {
        case let .unsupportedFormat(format):
            return "Calibre 不支持此转换格式：\(format.rawValue)"
        case .calibreNotInstalled:
            return "导入 MOBI 或 AZW3 需要先安装 Calibre 及其命令行工具 ebook-convert。"
        case let .conversionFailed(message):
            return "电子书转换失败：\(message)"
        case let .emptyOutput(url):
            return "转换后的文件为空：\(url.lastPathComponent)"
        }
    }
}

final class CalibreEBookImportService {
    private let epubImportService: EPUBImportService

    init(epubImportService: EPUBImportService) {
        self.epubImportService = epubImportService
    }

    func importBook(from url: URL, format: BookFormat) throws -> Book {
        guard format == .mobi || format == .azw3 else {
            throw CalibreEBookImportError.unsupportedFormat(format)
        }

        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("reader-calibre-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let outputURL = directory.appendingPathComponent("out.epub")
        try convertToEPUB(from: url, to: outputURL)

        let extracted = try epubImportService.extractContent(from: outputURL)
        let fallbackTitle = url.deletingPathExtension().lastPathComponent
        let title = extracted.metadata.title ?? fallbackTitle

        return Book(
            title: title,
            author: extracted.metadata.author,
            translator: extracted.metadata.translator,
            sourceURL: url,
            format: format,
            textContent: extracted.plainText,
            richHTMLContent: extracted.richHTML,
            tableOfContents: extracted.tableOfContents
        )
    }

    private func convertToEPUB(from url: URL, to outputURL: URL) throws {
        guard let executablePath = findExecutablePath() else {
            throw CalibreEBookImportError.calibreNotInstalled
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = [url.path, outputURL.path]

        let stderrPipe = Pipe()
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw CalibreEBookImportError.conversionFailed(error.localizedDescription)
        }

        // Drain stderr while the converter runs so a full pipe cannot block it.
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let stderrText = String(data: stderrData, encoding: .utf8) ?? ""

        guard process.terminationStatus == 0 else {
            let message = stderrText.trimmingCharacters(in: .whitespacesAndNewlines)
            throw CalibreEBookImportError.conversionFailed(message.isEmpty ? "未知错误" : message)
        }

        guard (try? outputURL.checkResourceIsReachable()) == true else {
            throw CalibreEBookImportError.emptyOutput(url)
        }
    }

    private func findExecutablePath() -> String? {
        let candidates = [
            "/usr/local/bin/ebook-convert",
            "/opt/homebrew/bin/ebook-convert",
            "/Applications/calibre.app/Contents/MacOS/ebook-convert"
        ]

        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }
}
