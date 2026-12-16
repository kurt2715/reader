import SwiftUI

@main
struct ReaderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var windowManager = WindowManager.shared
    @StateObject private var router = Container.shared.router
    @StateObject private var libraryViewModel = Container.shared.libraryViewModel

    var body: some Scene {
        WindowGroup("Reader") {
            RootView()
                .environmentObject(windowManager)
                .environmentObject(router)
                .environmentObject(libraryViewModel)
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            ReaderCommands()
        }
    }
}

private struct RootView: View {
    private let dragHeight: CGFloat = 36
    @State private var isPointerInside = false
    @EnvironmentObject private var windowManager: WindowManager
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var libraryViewModel: LibraryViewModel

    var body: some View {
        Group {
            switch router.currentRoute {
            case .library:
                LibraryView(viewModel: libraryViewModel) { selectedBook in
                    libraryViewModel.openBook(selectedBook) { hydratedBook in
                        guard let hydratedBook else { return }
                        router.open(book: hydratedBook)
                    }
                }
            case let .reader(book):
                ReaderView(book: book)
                    .padding(.bottom, 24)
                    .frame(minHeight: 70)
            }
        }
        .padding(.top, dragHeight)
        .frame(minWidth: 420, maxWidth: .infinity, minHeight: 80, maxHeight: .infinity)
        .background {
            if !windowManager.preferences.transparencyEnabled {
                if case .reader = router.currentRoute, windowManager.preferences.fontColor == .black {
                    Color(white: 0.96)
                } else {
                    LibraryView.backgroundColor
                }
            }
        }
        .overlay(alignment: .top) {
            WindowDragArea()
                .frame(height: dragHeight)
                .accessibilityHidden(true)
        }
        .overlay {
            if case let .reader(book) = router.currentRoute {
                ReadingControls(book: book, hovering: isPointerInside, headerHeight: dragHeight)
                    .id(book.id)
            }
        }
        .onHover { isPointerInside = $0 }
        .overlay {
            if isPointerInside {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.gray.opacity(0.42), lineWidth: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .onAppear {
            windowManager.applyCurrentStyleToMainWindowIfNeeded()
        }
    }
}

private struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}
}
