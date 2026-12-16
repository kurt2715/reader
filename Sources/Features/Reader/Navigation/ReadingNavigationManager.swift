import Foundation

struct ChapterStop: Equatable {
    let fraction: Double
    let title: String
}

extension BookTOCItem {
    var pdfIndex: Int? {
        guard token.hasPrefix("pdf-page:") else { return nil }
        return Int(token.dropFirst("pdf-page:".count))
    }

    var flattened: [BookTOCItem] { [self] + children.flatMap(\.flattened) }
}

final class ReadingNavigationManager: ObservableObject {
    static let shared = ReadingNavigationManager()

    enum Panel { case search, contents, settings }
    @Published var panel: Panel?
    @Published private(set) var canGoBackPosition = false
    @Published private(set) var chapters: [ChapterStop] = []
    @Published private(set) var canSeek = false

    private weak var owner: AnyObject?
    private var pushCurrentPositionAction: (() -> Void)?
    private var goBackAction: (() -> Void)?
    private var seekAction: ((Double) -> Void)?
    private var refreshAction: (() -> Void)?

    private init() {}

    func register(
        owner: AnyObject,
        seek: @escaping (Double) -> Void,
        refresh: @escaping () -> Void,
        pushCurrentPositionAction: @escaping () -> Void,
        goBackAction: @escaping () -> Void,
        canGoBack: Bool
    ) {
        self.owner = owner
        seekAction = seek
        refreshAction = refresh
        self.pushCurrentPositionAction = pushCurrentPositionAction
        self.goBackAction = goBackAction
        canGoBackPosition = canGoBack
        canSeek = true
        chapters = []
        refresh()
    }

    func setChapters(_ stops: [ChapterStop], owner: AnyObject) {
        guard self.owner === owner else { return }
        let sorted = stops.sorted { $0.fraction < $1.fraction }
        if chapters != sorted { chapters = sorted }
    }

    func refreshChapters() { refreshAction?() }

    func seek(to fraction: Double) {
        pushCurrentPosition()
        seekAction?(max(0, min(1, fraction)))
    }

    func updateCanGoBack(_ canGoBack: Bool) {
        canGoBackPosition = canGoBack
    }

    func clear(owner: AnyObject) {
        guard self.owner === owner else { return }
        self.owner = nil
        pushCurrentPositionAction = nil
        goBackAction = nil
        seekAction = nil
        refreshAction = nil
        chapters = []
        canSeek = false
        canGoBackPosition = false
    }

    func pushCurrentPosition() { pushCurrentPositionAction?() }
    func goBackToPreviousPosition() { goBackAction?() }
}
