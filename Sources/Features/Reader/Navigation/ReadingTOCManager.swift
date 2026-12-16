import Foundation

extension BookTOCItem {
    var optionalChildren: [BookTOCItem]? {
        children.isEmpty ? nil : children
    }
}

struct ReaderTOCProvider {
    let items: () -> [BookTOCItem]
    let activate: (_ token: String) -> Void
}

final class ReadingTOCManager: ObservableObject {
    static let shared = ReadingTOCManager()

    @Published var visibleItems: [BookTOCItem] = []

    private var activeOwner: String?
    private var provider: ReaderTOCProvider?

    private init() {}

    func register(owner: String, provider: ReaderTOCProvider) {
        activeOwner = owner
        self.provider = provider
        visibleItems = provider.items()
    }

    func unregister(owner: String) {
        guard activeOwner == owner else { return }
        activeOwner = nil
        provider = nil
        visibleItems = []
    }

    func refresh() {
        visibleItems = provider?.items() ?? []
    }

    func activate(token: String) {
        guard let provider else { return }
        provider.activate(token)
    }
}
