import SwiftUI

struct ReaderSearchPanel: View {
    let dismiss: () -> Void
    @ObservedObject private var searchManager = ReadingSearchManager.shared
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TextField("输入关键字", text: $searchManager.query)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onAppear { focused = true }
                    .onSubmit {
                        searchManager.performSearch()
                    }

                Button("搜索") {
                    searchManager.performSearch()
                }
                .keyboardShortcut(.return, modifiers: [])
            }

            if searchManager.isSearching {
                ProgressView("搜索中...")
            }

            List(searchManager.results) { result in
                Button {
                    searchManager.activate(result)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(highlighted(result.excerpt, query: searchManager.query))
                            .lineLimit(2)
                        Text(result.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            HStack {
                Text("结果数：\(searchManager.results.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("关闭") {
                    dismiss()
                }
            }
        }
        .padding(16)
    }

    private func highlighted(_ text: String, query: String) -> AttributedString {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return AttributedString(text) }

        let nsText = text as NSString
        var attributed = AttributedString(text)
        var searchRange = NSRange(location: 0, length: nsText.length)

        while searchRange.length > 0 {
            let found = nsText.range(of: trimmedQuery, options: [.caseInsensitive], range: searchRange)
            if found.location == NSNotFound { break }
            if let range = Range(found, in: attributed) {
                attributed[range].backgroundColor = .yellow.opacity(0.7)
                attributed[range].foregroundColor = .black
            }

            let nextLocation = found.location + max(found.length, 1)
            if nextLocation >= nsText.length { break }
            searchRange = NSRange(location: nextLocation, length: nsText.length - nextLocation)
        }

        return attributed
    }
}
