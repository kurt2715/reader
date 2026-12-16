import SwiftUI

struct ReaderCommands: Commands {
    @ObservedObject private var windowManager = WindowManager.shared
    @ObservedObject private var router = Container.shared.router
    @ObservedObject private var navigationManager = ReadingNavigationManager.shared

    var body: some Commands {
        CommandMenu("阅读") {
            Button("返回书库") {
                router.showLibrary()
            }
            .keyboardShortcut("h", modifiers: [.command, .shift])
            .disabled(!isReadingRoute)

            Button("返回上一个位置") {
                navigationManager.goBackToPreviousPosition()
            }
            .keyboardShortcut("[", modifiers: [.command])
            .disabled(!navigationManager.canGoBackPosition)

            Button("全文检索...") {
                navigationManager.panel = .search
            }
            .keyboardShortcut("f", modifiers: [.command])
            .disabled(!isReadingRoute)

            Button("图片备注") {
                if case let .reader(book) = router.currentRoute {
                    navigationManager.panel = nil
                    ImageNotesWindow.shared.toggle(book)
                }
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])
            .disabled(!isReadingRoute)

            Button("目录...") {
                navigationManager.panel = .contents
            }
            .keyboardShortcut("t", modifiers: [.command])
            .disabled(!isReadingRoute)

            Divider()

            Button(windowManager.preferences.transparencyEnabled ? "关闭透明模式" : "开启透明模式") {
                windowManager.toggleTransparency()
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])

            Divider()

            Button("增加不透明度 10%") {
                windowManager.adjustOpacity(by: 0.1)
            }
            .keyboardShortcut("]", modifiers: [.command, .option])

            Button("降低不透明度 10%") {
                windowManager.adjustOpacity(by: -0.1)
            }
            .keyboardShortcut("[", modifiers: [.command, .option])

            Divider()

            Menu("不透明度") {
                ForEach(ReaderPreferences.opacityPresets, id: \.self) { percent in
                    let value = Double(percent) / 100
                    Button(opacityLabel("\(percent)%", value: value)) { windowManager.setOpacity(value) }
                }
            }

            Divider()

            Button(pdfModeLabel("PDF 原版排版", mode: .original)) {
                windowManager.setPDFReadingMode(.original)
            }
            .disabled(!isReadingPDFRoute)

            Button(pdfModeLabel("PDF 文本模式", mode: .reflowedText)) {
                windowManager.setPDFReadingMode(.reflowedText)
            }
            .disabled(!isReadingPDFRoute)

            Divider()

            Button(fontColorLabel("白色文字", color: .white)) {
                windowManager.setFontColor(.white)
            }
            Button(fontColorLabel("黑色文字", color: .black)) {
                windowManager.setFontColor(.black)
            }

            Divider()

            Button("放大字号") {
                windowManager.adjustFontSize(by: 1)
            }
            .keyboardShortcut("=", modifiers: [.command])

            Button("缩小字号") {
                windowManager.adjustFontSize(by: -1)
            }
            .keyboardShortcut("-", modifiers: [.command])

            Divider()

            Menu("字号") {
                ForEach(ReaderPreferences.fontPresets, id: \.self) { size in
                    Button(fontLabel(String(size), value: Double(size))) {
                        windowManager.setFontSize(Double(size))
                    }
                }
            }
        }
    }

    private func opacityLabel(_ title: String, value: Double) -> String {
        abs(windowManager.preferences.opacity - value) < 0.01 ? "\(title) ✓" : title
    }

    private func fontLabel(_ title: String, value: Double) -> String {
        abs(windowManager.preferences.fontSize - value) < 0.1 ? "字号 \(title) ✓" : "字号 \(title)"
    }

    private func fontColorLabel(_ title: String, color: ReaderFontColor) -> String {
        windowManager.preferences.fontColor == color ? "\(title) ✓" : title
    }

    private func pdfModeLabel(_ title: String, mode: PDFReadingMode) -> String {
        windowManager.preferences.pdfReadingMode == mode ? "\(title) ✓" : title
    }

    private var isReadingRoute: Bool {
        if case .reader = router.currentRoute {
            return true
        }
        return false
    }

    private var isReadingPDFRoute: Bool {
        if case let .reader(book) = router.currentRoute {
            return book.format == .pdf
        }
        return false
    }
}
