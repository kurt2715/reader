import SwiftUI
import UniformTypeIdentifiers

private final class NotesWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection([.command, .shift, .option, .control]) == [.command, .shift],
           event.charactersIgnoringModifiers?.lowercased() == "i", attachedSheet == nil {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

@MainActor
final class ImageNotesWindow {
    static let shared = ImageNotesWindow()
    private var path: String?
    private lazy var window: NSWindow = {
        let window = NotesWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 560),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentMinSize = NSSize(width: 440, height: 300)
        window.center()
        window.setFrameAutosaveName("ReaderImageNotes")
        return window
    }()

    func toggle(_ book: Book) {
        if path == book.sourceURL.path && window.isKeyWindow {
            window.performClose(nil)
        } else {
            show(book)
        }
    }

    func show(_ book: Book) {
        let key = book.sourceURL.path
        window.title = "图片备注 · \(book.title)"
        if path != key || !window.isVisible {
            path = key
            window.contentView = NSHostingView(rootView: ImageNotesView(book: key) { [weak self] in
                self?.window.performClose(nil)
            })
        }
        window.makeKeyAndOrderFront(nil)
    }
}

struct ImageNotesView: View {
    let book: String
    let close: () -> Void
    @ObservedObject private var store = ImageNoteStore.shared
    @State private var index = 0
    @State private var zoom = 1.0
    @State private var image: NSImage?
    @State private var loading = false
    @State private var choosing = false
    @State private var replacing = false
    @State private var errorMessage: String?

    private var paths: [String] { store.paths(for: book) }
    private var current: String? { paths.indices.contains(index) ? paths[index] : nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if let current {
                    Menu {
                        ForEach(paths.indices, id: \.self) { i in
                            Button("\(i + 1). \(URL(fileURLWithPath: paths[i]).lastPathComponent)") { index = i }
                        }
                    } label: {
                        Text(URL(fileURLWithPath: current).lastPathComponent)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .menuStyle(.borderlessButton)
                    .help(current)
                } else {
                    Text("图片备注").font(.headline)
                }
                Spacer()
                Button { choose(replace: false) } label: {
                    Label("添加图片", systemImage: "plus")
                }
                if let current {
                    Menu {
                        Button("在访达中显示") {
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: current)])
                        }
                        Button("重新链接…") { choose(replace: true) }
                        Divider()
                        Button("移除链接", role: .destructive) {
                            var next = paths
                            next.remove(at: index)
                            save(next, select: min(index, max(0, next.count - 1)))
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("管理图片链接")
                }
            }
            .padding(.horizontal, 16).frame(height: 46)
            Divider()
            ZStack {
                Color.black.opacity(0.07)
                if current == nil {
                    ContentUnavailableView("还没有图片备注", systemImage: "photo.on.rectangle",
                        description: Text("点击「添加图片」可多选本地图片。仅保存链接，原图保留在原处。"))
                } else if loading {
                    ProgressView()
                } else if let image {
                    GeometryReader { geo in
                        let fit = min(geo.size.width / image.size.width, geo.size.height / image.size.height)
                        ScrollView([.horizontal, .vertical]) {
                            Image(nsImage: image).resizable().interpolation(.high)
                                .frame(width: image.size.width * fit * zoom, height: image.size.height * fit * zoom)
                                .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                                .onTapGesture(count: 2) { zoom = zoom == 1 ? 2 : 1 }
                        }
                        .defaultScrollAnchor(.center)
                        .id(current)
                    }
                } else {
                    VStack(spacing: 12) {
                        Text("无法打开图片，请检查文件位置或格式。")
                        Text(current ?? "").foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                        Button("重新链接…") { choose(replace: true) }
                    }.padding()
                }
            }
            if current != nil {
                Divider()
                HStack(spacing: 14) {
                    Button { index -= 1 } label: { Image(systemName: "chevron.left") }
                        .disabled(index == 0).keyboardShortcut(.leftArrow, modifiers: []).help("上一张")
                    Text("\(index + 1) / \(paths.count)").monospacedDigit()
                    Button { index += 1 } label: { Image(systemName: "chevron.right") }
                        .disabled(index >= paths.count - 1).keyboardShortcut(.rightArrow, modifiers: []).help("下一张")
                    Spacer()
                    Button { zoom = max(1, zoom / 1.5) } label: { Image(systemName: "minus.magnifyingglass") }
                        .disabled(zoom <= 1).help("缩小")
                    Button("适应窗口") { zoom = 1 }
                    Button { zoom = min(12, zoom * 1.5) } label: { Image(systemName: "plus.magnifyingglass") }
                        .disabled(image == nil || zoom >= 12).help("放大")
                }
                .padding(.horizontal, 16).frame(height: 44)
            }
        }
        .frame(minWidth: 440, minHeight: 300)
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: current) {
            image = nil
            zoom = 1
            guard let current else { return }
            loading = true
            let data = await Task.detached(priority: .userInitiated) {
                try? Data(contentsOf: URL(fileURLWithPath: current), options: .mappedIfSafe)
            }.value
            guard !Task.isCancelled else { return }
            if let data, let loaded = NSImage(data: data), loaded.size.width > 0, loaded.size.height > 0 {
                image = loaded
            }
            loading = false
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.image], allowsMultipleSelection: !replacing) { result in
            do {
                let selected = try result.get().map { $0.standardizedFileURL.path }
                guard let first = selected.first else { return }
                var next = paths
                if replacing, next.indices.contains(index) {
                    next[index] = first
                } else {
                    next.append(contentsOf: selected)
                }
                save(next, select: next.firstIndex(of: first) ?? 0)
            } catch { errorMessage = error.localizedDescription }
        }
        .alert("无法更新图片备注", isPresented: Binding(get: { errorMessage != nil }, set: { _ in errorMessage = nil })) {
            Button("好") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
        .onExitCommand(perform: close)
    }

    private func choose(replace: Bool) {
        replacing = replace
        choosing = true
    }

    private func save(_ next: [String], select: Int) {
        do {
            try store.update(next, for: book)
            index = select
        } catch { errorMessage = error.localizedDescription }
    }
}
