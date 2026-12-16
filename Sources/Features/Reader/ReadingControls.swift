import SwiftUI

struct ReadingControls: View {
    let book: Book
    let hovering: Bool
    let headerHeight: CGFloat
    @EnvironmentObject private var window: WindowManager
    @EnvironmentObject private var router: AppRouter
    @ObservedObject private var navigation = ReadingNavigationManager.shared
    @State private var dragging = false

    private var visible: Bool { hovering || navigation.panel != nil || dragging }
    private var originalPDF: Bool { book.format == .pdf && window.preferences.pdfReadingMode == .original }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .top) {
                VStack(spacing: 0) {
                    toolbar.frame(height: headerHeight)
                    Spacer(minLength: 0)
                    ReadingProgressBar(book: book, originalPDF: originalPDF, dragging: $dragging)
                        .frame(height: 32)
                        .padding(.horizontal, 24)
                }
                .opacity(visible ? 1 : 0)
                .animation(.easeInOut(duration: 0.15), value: visible)
                .allowsHitTesting(visible)
                .accessibilityHidden(!visible)

                if let panel = navigation.panel {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { close() }
                        .padding(.top, headerHeight)
                    panelBody(panel)
                        .frame(width: min(geometry.size.width - 32, panel == .settings ? 310 : 370),
                               height: min(geometry.size.height - headerHeight - 8, panelHeight(panel)))
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12)) }
                        .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
                        .padding(.horizontal, 16)
                        .padding(.top, headerHeight)
                        .frame(maxWidth: .infinity, alignment: panel == .contents ? .leading : .trailing)
                        .onExitCommand(perform: close)
                }
            }
            .task(id: geometry.size) {
                try? await Task.sleep(for: .milliseconds(200))
                if !Task.isCancelled { navigation.refreshChapters() }
            }
        }
        .environment(\.colorScheme, window.preferences.fontColor == .white ? .dark : .light)
        .onChange(of: hovering) { _, inside in
            if !inside { close() }
        }
        .onDisappear { close() }
    }

    private func close() { navigation.panel = nil }

    private func toggle(_ panel: ReadingNavigationManager.Panel) {
        navigation.panel = navigation.panel == panel ? nil : panel
    }

    private var toolbar: some View {
        HStack(spacing: 4) {
            tool("书库", symbol: "books.vertical") { router.showLibrary() }
            tool("返回上一个阅读位置", symbol: "arrow.uturn.backward", action: navigation.goBackToPreviousPosition)
                .disabled(!navigation.canGoBackPosition)
            tool("目录", symbol: "list.bullet") { toggle(.contents) }
            Text(book.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
            tool("图片备注（⇧⌘I）", symbol: "photo.on.rectangle") {
                close()
                ImageNotesWindow.shared.show(book)
            }
            tool("全文检索", symbol: "magnifyingglass") { toggle(.search) }
            tool("阅读设置", symbol: nil) { toggle(.settings) }
            tool(window.preferences.transparencyEnabled ? "关闭透明模式" : "开启透明模式",
                 symbol: "circle.lefthalf.filled", action: window.toggleTransparency)
        }
        .padding(.horizontal, 16)
    }

    private func tool(_ title: String, symbol: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let symbol { Image(systemName: symbol) } else { Text("字") }
            }
            .font(.system(size: 15, weight: .medium))
            .frame(width: 30, height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.primary.opacity(0.78))
        .help(title)
        .accessibilityLabel(title)
    }

    private func panelHeight(_ panel: ReadingNavigationManager.Panel) -> CGFloat {
        panel == .settings ? (book.format == .pdf ? 265 : 218) : 400
    }

    @ViewBuilder private func panelBody(_ panel: ReadingNavigationManager.Panel) -> some View {
        switch panel {
        case .contents: ReaderTOCPanel(dismiss: close)
        case .search: ReaderSearchPanel(dismiss: close)
        case .settings: ReadingSettings(isPDF: book.format == .pdf)
        }
    }
}

private struct ReadingSettings: View {
    let isPDF: Bool
    @EnvironmentObject private var window: WindowManager
    private var preferences: ReaderPreferences { window.preferences }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    Text("字号")
                    Spacer()
                    Button { window.adjustFontSize(by: -1) } label: { Image(systemName: "minus") }
                        .disabled(preferences.fontSize <= 12).help("缩小字号")
                    Text(String(Int(preferences.fontSize))).monospacedDigit().frame(width: 30)
                    Button { window.adjustFontSize(by: 1) } label: { Image(systemName: "plus") }
                        .disabled(preferences.fontSize >= 42).help("放大字号")
                }
                HStack(spacing: 2) {
                    ForEach(ReaderPreferences.fontPresets, id: \.self) { size in
                        Button { window.setFontSize(Double(size)) } label: {
                            Text(String(size)).frame(maxWidth: .infinity, minHeight: 24)
                                .background(.primary.opacity(Int(preferences.fontSize) == size ? 0.16 : 0),
                                            in: RoundedRectangle(cornerRadius: 5))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                HStack {
                    Text("文字颜色")
                    Spacer()
                    Picker("文字颜色", selection: Binding(get: { preferences.fontColor }, set: window.setFontColor)) {
                        Text("黑色").tag(ReaderFontColor.black)
                        Text("白色").tag(ReaderFontColor.white)
                    }.pickerStyle(.segmented).labelsHidden()
                }
                Divider()
                HStack {
                    Text("透明模式")
                    Spacer()
                    Toggle("透明模式", isOn: Binding(get: { preferences.transparencyEnabled }, set: { enabled in
                        if enabled != preferences.transparencyEnabled { window.toggleTransparency() }
                    })).toggleStyle(.switch).labelsHidden()
                }
                HStack {
                    Text("不透明度")
                    Slider(value: Binding(get: { preferences.opacity }, set: window.setOpacity),
                           in: 0.5...1, step: 0.1)
                    Text(preferences.opacity.formatted(.percent)).monospacedDigit().frame(width: 44)
                }.disabled(!preferences.transparencyEnabled)
                if isPDF {
                    Divider()
                    HStack {
                        Text("PDF 排版")
                        Spacer()
                        Picker("PDF 排版", selection: Binding(get: { preferences.pdfReadingMode }, set: window.setPDFReadingMode)) {
                            Text("原版").tag(PDFReadingMode.original)
                            Text("文本模式").tag(PDFReadingMode.reflowedText)
                        }.pickerStyle(.segmented).labelsHidden()
                    }
                }
            }
            .padding(16)
        }
    }
}

private struct ReadingProgressBar: View {
    let book: Book
    let originalPDF: Bool
    @Binding var dragging: Bool
    @ObservedObject private var store = ReadingProgressStore.shared
    @ObservedObject private var navigation = ReadingNavigationManager.shared
    @Environment(\.colorScheme) private var scheme
    @State private var preview: Double?
    @State private var hoverFraction: Double?

    private var progress: BookReadingProgress? { store.progress(for: book.sourceURL.path) }
    private var count: Int { max(1, progress?.pdfPageCount ?? 1) }
    private var fraction: Double {
        if originalPDF { return min(1, Double(progress?.pdfPageIndex ?? 0) / Double(max(1, count - 1))) }
        return progress?.textScrollRatio ?? 0
    }
    private func label(_ value: Double) -> String {
        if originalPDF { return "\(Int((value * Double(count - 1)).rounded()) + 1) / \(count) 页" }
        return "\(value >= 1 ? 100 : min(99, Int((value * 100).rounded())))%"
    }

    var body: some View {
        let value = preview ?? (dragging ? nil : hoverFraction) ?? fraction
        let accent = scheme == .dark ? Color(red: 0.65, green: 0.77, blue: 0.70) : Color(red: 0.20, green: 0.40, blue: 0.32)
        HStack(spacing: 14) {
            if !navigation.chapters.isEmpty {
                let chapter = navigation.chapters.last { $0.fraction <= value + 0.000001 }
                Text(chapter?.title ?? "正文").lineLimit(1).frame(width: 124, alignment: .leading)
            }
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let x = width * (preview ?? fraction)
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.16)).frame(height: 3)
                    Capsule().fill(accent).frame(width: x, height: 3)
                    Circle().fill(accent).frame(width: 9, height: 9).offset(x: x - 4.5)
                    if let hoverFraction, !dragging {
                        Circle().fill(accent.opacity(0.6)).frame(width: 7, height: 7).offset(x: width * hoverFraction - 3.5)
                    }
                }
                .frame(height: geo.size.height)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point): hoverFraction = min(1, max(0, point.x / width))
                    case .ended: hoverFraction = nil
                    }
                }
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    dragging = true
                    preview = min(1, max(0, drag.location.x / width))
                }.onEnded { drag in
                    navigation.seek(to: drag.location.x / width)
                    preview = nil
                    dragging = false
                })
                .accessibilityElement()
                .accessibilityLabel("阅读进度")
                .accessibilityValue(label(fraction))
                .accessibilityAdjustableAction { direction in
                    navigation.seek(to: fraction + (direction == .increment ? 0.01 : -0.01))
                }
                .disabled(!navigation.canSeek)
            }
            Text(label(1)).monospacedDigit().hidden()
                .overlay(alignment: .trailing) { Text(label(value)).monospacedDigit() }
                .fixedSize()
        }
        .font(.system(size: 12))
        .foregroundStyle(.primary.opacity(0.72))
        .onChange(of: navigation.panel) { _, _ in hoverFraction = nil }
    }
}
