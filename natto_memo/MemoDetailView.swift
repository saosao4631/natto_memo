import SwiftUI

struct MemoDetailView: View {
    @EnvironmentObject private var store: MemoStore
    @Environment(\.dismiss) private var dismiss

    let memo: Memo
    @State private var title: String
    @State private var content: String

    init(memo: Memo) {
        self.memo = memo
        _title   = State(initialValue: memo.title)
        _content = State(initialValue: memo.content)
    }

    var body: some View {
        NavigationView {
            VStack(alignment: .leading, spacing: 0) {
                TextField("題名", text: $title)
                    .font(.title2.bold())
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 14)

                Divider()

                TextEditor(text: $content)
                    .font(.body)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        store.graph.memos.removeAll { $0.id == memo.id }
                        store.graph.edges.removeAll { $0.parentID == memo.id || $0.childID == memo.id }
                        dismiss()
                    } label: {
                        Label("削除", systemImage: "trash")
                            .foregroundStyle(.red)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完了") {
                        var updated = memo
                        updated.title   = title
                        updated.content = content
                        store.graph.updateMemo(updated)
                        dismiss()
                    }
                    .bold()
                }
            }
        }
    }
}
