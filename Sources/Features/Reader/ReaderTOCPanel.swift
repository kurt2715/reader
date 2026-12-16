import SwiftUI

struct ReaderTOCPanel: View {
    let dismiss: () -> Void
    @ObservedObject private var tocManager = ReadingTOCManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if tocManager.visibleItems.isEmpty {
                Text("当前书籍没有可用目录")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(tocManager.visibleItems, children: \.optionalChildren) { item in
                    Button {
                        tocManager.activate(token: item.token)
                        dismiss()
                    } label: {
                        Text(item.title)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Text("目录项：\(flattenedCount(tocManager.visibleItems))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("关闭") {
                    dismiss()
                }
            }
        }
        .padding(16)
        .onAppear {
            tocManager.refresh()
        }
    }

    private func flattenedCount(_ items: [BookTOCItem]) -> Int {
        items.reduce(0) { partial, item in
            partial + 1 + flattenedCount(item.children)
        }
    }
}
