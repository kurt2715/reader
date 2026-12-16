import Foundation
import Combine

// Store paths separately from the catalog so refreshing book metadata never drops notes.
final class ImageNoteStore: ObservableObject {
    static let shared = ImageNoteStore()
    private let file: URL
    @Published private var links: [String: [String]] = [:]
    private var loadError: Error?

    init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("Reader")) {
        file = directory.appendingPathComponent("image_notes.json")
        do {
            if FileManager.default.fileExists(atPath: file.path) {
                links = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: file))
            }
        } catch { loadError = error }
    }

    func paths(for book: String) -> [String] { links[book] ?? [] }

    func update(_ paths: [String], for book: String) throws {
        if let loadError { throw loadError }
        var updated = links
        var seen = Set<String>()
        updated[book] = paths.isEmpty ? nil : paths.filter { seen.insert($0).inserted }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: file, options: .atomic)
        links = updated
    }
}
