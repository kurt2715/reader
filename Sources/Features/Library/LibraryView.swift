import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var windowManager: WindowManager
    @ObservedObject var viewModel: LibraryViewModel
    let onOpenBook: (Book) -> Void

    @ObservedObject private var progressStore = ReadingProgressStore.shared
    @State private var metadataTranslatorDraft = ""
    @State private var showingImporter = false
    @State private var bookPendingRemoval: Book?
    @State private var bookPendingMetadataEdit: Book?
    @State private var metadataTitleDraft = ""
    @State private var metadataAuthorDraft = ""
    @State private var searchText = ""
    @State private var isSearchVisible = false
    @FocusState private var isSearchFieldFocused: Bool

    static let backgroundColor = Color(red: 0.11, green: 0.11, blue: 0.12)

    private var libraryColorScheme: ColorScheme {
        let preferences = windowManager.preferences
        return preferences.transparencyEnabled && preferences.fontColor == .black ? .light : .dark
    }

    var body: some View {
        let results = filteredBooks
        ZStack {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("书库")
                        .font(.system(size: 27, weight: .bold))
                    if !isSearchVisible {
                        Text("\(viewModel.books.count) 本")
                            .foregroundStyle(.secondary)
                            .offset(y: 3)
                    }

                    Spacer()

                    if !viewModel.books.isEmpty, isSearchVisible {
                        TextField("搜索", text: $searchText)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 220)
                            .focused($isSearchFieldFocused)
                            .onSubmit {
                                hideSearch()
                            }
                    }

                    if !viewModel.books.isEmpty {
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                isSearchVisible.toggle()
                                if !isSearchVisible {
                                    searchText = ""
                                    isSearchFieldFocused = false
                                } else {
                                    isSearchFieldFocused = true
                                }
                            }
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 17, weight: .regular))
                                .frame(width: 28, height: 28)
                        }
                        .foregroundStyle(.secondary)
                        .help("搜索")
                        .buttonStyle(.borderless)
                    }

                    Button {
                        showingImporter = true
                    } label: {
                        Image(systemName: "tray.and.arrow.down")
                            .font(.system(size: 17, weight: .regular))
                            .frame(width: 28, height: 28)
                    }
                    .foregroundStyle(.secondary)
                    .help("导入图书")
                    .buttonStyle(.borderless)
                    .disabled(viewModel.isImporting)
                }

                .padding(.horizontal, 10)

                if viewModel.books.isEmpty {
                    ContentUnavailableView(
                        "书库里还没有书",
                        systemImage: "books.vertical",
                        description: Text("点击右上角导入 TXT、PDF、EPUB、MOBI 或 AZW3 文件。")
                    )
                    .foregroundStyle(.secondary)
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                        .foregroundStyle(.secondary)
                } else {
                    GeometryReader { geometry in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(results) { book in
                                    LibraryRow(
                                        book: book,
                                        progress: progressStore.progress(for: book.sourceURL.path),
                                        originalPDF: book.format == .pdf && windowManager.preferences.pdfReadingMode == .original,
                                        compact: geometry.size.width < 540,
                                        open: { onOpenBook(book) },
                                        edit: { beginMetadataEdit(for: book) },
                                        remove: { bookPendingRemoval = book }
                                    )
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)


            if viewModel.isImporting {
                ProgressView("正在载入…")
                    .padding(16)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .environment(\.colorScheme, libraryColorScheme)
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: supportedContentTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case let .success(urls):
                viewModel.importFiles(from: urls) { importedBooks in
                    if let firstBook = importedBooks.first {
                        onOpenBook(firstBook)
                    }
                }
            case let .failure(error):
                viewModel.importErrorMessage = error.localizedDescription
            }
        }
        .alert("导入失败", isPresented: importErrorBinding) {
            Button("好", role: .cancel) {
                viewModel.importErrorMessage = nil
            }
        } message: {
            Text(viewModel.importErrorMessage ?? "未知错误")
        }
        .alert(
            "从书库移除？",
            isPresented: removeAlertBinding,
            presenting: bookPendingRemoval
        ) { book in
            Button("移除", role: .destructive) {
                viewModel.removeBookFromLibrary(book)
                bookPendingRemoval = nil
            }
            Button("取消", role: .cancel) {
                bookPendingRemoval = nil
            }
        } message: { _ in
            Text("仅从书库移除这本书，本地文件会保留。")
        }
        .sheet(item: $bookPendingMetadataEdit) { book in
            MetadataEditorSheet(
                book: book,
                title: $metadataTitleDraft,
                author: $metadataAuthorDraft,
                translator: $metadataTranslatorDraft,
                onCancel: {
                    bookPendingMetadataEdit = nil
                },
                onSave: {
                    viewModel.updateMetadata(
                        for: book,
                        title: metadataTitleDraft,
                        author: metadataAuthorDraft,
                        translator: metadataTranslatorDraft
                    )
                    bookPendingMetadataEdit = nil
                }
            )
        }
        .onChange(of: isSearchFieldFocused) { _, focused in
            if !focused, isSearchVisible {
                hideSearch()
            }
        }
    }

    private func hideSearch() {
        withAnimation(.easeInOut(duration: 0.15)) {
            isSearchVisible = false
            searchText = ""
            isSearchFieldFocused = false
        }
    }

    private var filteredBooks: [Book] {
        let books = viewModel.books.sorted {
            let lhs = progressStore.progress(for: $0.sourceURL.path)?.lastOpened ?? .distantPast
            let rhs = progressStore.progress(for: $1.sourceURL.path)?.lastOpened ?? .distantPast
            return lhs > rhs
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return books }

        return books.filter { book in
            let searchableValues = [
                book.title,
                book.author ?? "",
                book.translator ?? "",
                book.displayTitleAndAuthor,
                book.sourceURL.lastPathComponent,
                book.sourceURL.deletingPathExtension().lastPathComponent,
                book.sourceURL.path
            ]
            return searchableValues.contains { value in
                value.localizedCaseInsensitiveContains(query)
            }
        }
    }

    private func beginMetadataEdit(for book: Book) {
        metadataTitleDraft = book.title
        metadataAuthorDraft = book.author ?? ""
        metadataTranslatorDraft = book.translator ?? ""
        bookPendingMetadataEdit = book
    }

    private var supportedContentTypes: [UTType] {
        var types: [UTType] = [.plainText, .utf8PlainText, .text, .pdf, .data]
        if let epub = UTType(filenameExtension: "epub") {
            types.append(epub)
        }
        if let mobi = UTType(filenameExtension: "mobi") {
            types.append(mobi)
        }
        if let azw3 = UTType(filenameExtension: "azw3") {
            types.append(azw3)
        }
        return types
    }

    private var importErrorBinding: Binding<Bool> {
        Binding(
            get: { viewModel.importErrorMessage != nil },
            set: { newValue in
                if !newValue {
                    viewModel.importErrorMessage = nil
                }
            }
        )
    }

    private var removeAlertBinding: Binding<Bool> {
        Binding(
            get: { bookPendingRemoval != nil },
            set: { newValue in
                if !newValue {
                    bookPendingRemoval = nil
                }
            }
        )
    }
}

private struct MetadataEditorSheet: View {
    let book: Book
    @Binding var title: String
    @Binding var author: String
    @Binding var translator: String
    let onCancel: () -> Void
    let onSave: () -> Void

    private var canSave: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("编辑图书信息")
                .font(.headline)

            VStack(alignment: .leading, spacing: 10) {
                TextField("书名", text: $title)
                    .textFieldStyle(.roundedBorder)
                TextField("作者", text: $author)
                    .textFieldStyle(.roundedBorder)
                TextField("译者", text: $translator)
                    .textFieldStyle(.roundedBorder)
            }

            Text(book.sourceURL.path)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("保存", action: onSave)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

private struct LibraryRow: View {
    let book: Book
    let progress: BookReadingProgress?
    let originalPDF: Bool
    let compact: Bool
    let open: () -> Void
    let edit: () -> Void
    let remove: () -> Void
    @State private var hovering = false
    @Environment(\.colorScheme) private var colorScheme

    private var sage: Color {
        colorScheme == .dark
            ? Color(red: 0.68, green: 0.77, blue: 0.7)
            : Color(red: 0.22, green: 0.39, blue: 0.29)
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: open) {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(book.title)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(Color.primary.opacity(0.94))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if book.author != nil || book.translator != nil {
                            HStack(spacing: 10) {
                                if let author = book.author {
                                    Text(author).foregroundStyle(Color.primary.opacity(0.7))
                                }
                                if let translator = book.translator {
                                    if book.author != nil { Divider().frame(height: 12) }
                                    Text("\(translator) 译").foregroundStyle(Color.primary.opacity(0.56))
                                }
                            }
                            .font(.system(size: 13))
                            .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    progressView
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(Color.primary.opacity(0.74))
                        .fixedSize()
                }
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, minHeight: 80)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(book.sourceURL.path)

            BookMenuButton(items: actions)
                .frame(width: 32, height: 32)
                .opacity(hovering ? 1 : 0)
        }
        .padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(hovering ? 0.05 : 0)))
        .overlay(alignment: .top) { Divider().padding(.horizontal, 10) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            ForEach(actions, id: \.title) { item in
                Button(item.title, role: item.role, action: item.perform)
            }
        }
    }

    private var actions: [BookMenuAction] {
        [
            BookMenuAction(title: "图片备注") { ImageNotesWindow.shared.show(book) },
            BookMenuAction(title: "编辑图书信息", perform: edit),
            BookMenuAction(title: "从书库移除", role: .destructive, perform: remove)
        ]
    }

    @ViewBuilder private var progressView: some View {
        if let ratio = progress?.fraction(originalPDF: originalPDF), ratio > 0 {
            if ratio >= 1 {
                Text("已读").foregroundStyle(sage)
            } else {
                HStack(spacing: 12) {
                    if !compact {
                        Capsule().fill(Color.primary.opacity(0.16))
                            .frame(width: 84, height: 3)
                            .overlay(alignment: .leading) {
                                Capsule().fill(sage).frame(width: max(3, 84 * ratio))
                            }
                    }
                    Text("\(min(99, max(1, Int((ratio * 100).rounded()))))%")
                        .frame(width: 36, alignment: .trailing)
                }
            }
        } else if originalPDF, let index = progress?.pdfPageIndex {
            Text("第 \(index + 1) 页")
        } else {
            Text("未读").foregroundStyle(.secondary)
        }
    }
}

private struct BookMenuAction {
    let title: String
    var role: ButtonRole? = nil
    let perform: () -> Void
}

private struct BookMenuButton: NSViewRepresentable {
    let items: [BookMenuAction]

    final class ButtonView: NSButton {
        var items: [BookMenuAction] = []

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        @objc func showActions() {
            let menu = NSMenu()
            for (index, item) in items.enumerated() {
                let entry = menu.addItem(withTitle: item.title, action: #selector(choose(_:)), keyEquivalent: "")
                entry.target = self
                entry.tag = index
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY), in: self)
        }

        @objc private func choose(_ sender: NSMenuItem) {
            items[sender.tag].perform()
        }
    }

    func makeNSView(context: Context) -> ButtonView {
        let button = ButtonView()
        button.title = ""
        button.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "更多操作")
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.target = button
        button.action = #selector(ButtonView.showActions)
        button.toolTip = "更多操作"
        return button
    }

    func updateNSView(_ button: ButtonView, context: Context) {
        button.items = items
    }
}
