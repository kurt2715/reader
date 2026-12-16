import Foundation

struct PersistedBookEntry: Codable {
    let title: String
    let author: String?
    let translator: String?
    let usesCustomMetadata: Bool?
    let sourcePath: String
    let formatRawValue: String
}

final class LibraryCatalogStore {
    static let shared = LibraryCatalogStore()

    private let fileURL: URL

    init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("Reader")) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("library_catalog.json")
    }

    func load() -> [PersistedBookEntry] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        guard let entries = try? JSONDecoder().decode([PersistedBookEntry].self, from: data) else { return [] }
        return entries
    }

    func save(_ entries: [PersistedBookEntry]) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
