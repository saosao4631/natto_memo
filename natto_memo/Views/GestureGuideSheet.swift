import SwiftUI

/// ジェスチャ操作の一覧シート。初回起動時と設定画面から表示する。
struct GestureGuideSheet: View {
    @Environment(\.dismiss) private var dismiss

    private struct Item: Identifiable {
        let id = UUID()
        let icon: String
        let title: String
        let detail: String
    }

    private let items: [Item] = [
        Item(icon: "hand.tap", title: "タップ", detail: "フォルダを選択。もう一度タップで解除"),
        Item(icon: "plus.circle", title: "空白をダブルタップ", detail: "その場所に新しいフォルダを作成"),
        Item(icon: "folder", title: "フォルダをダブルタップ", detail: "名前・メモの編集画面を開く"),
        Item(icon: "hand.draw", title: "ドラッグ", detail: "フォルダを移動。勢いをつけて離すと投げられる"),
        Item(icon: "link", title: "重ねて離す", detail: "フォルダ同士を重ねるとリンクがつながる"),
        Item(icon: "scissors", title: "線をスワイプ", detail: "リンクの線を横切るようになぞると切断"),
        Item(icon: "arrow.up.left.and.arrow.down.right", title: "ピンチ / 空白ドラッグ", detail: "ズームと画面の移動"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(items) { item in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: item.icon)
                                .font(.system(size: 18, weight: .medium))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 34, height: 34)
                                .background(Color.primary.opacity(0.06), in: Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title)
                                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                Text(item.detail)
                                    .font(.system(.caption, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("操作ガイド")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("閉じる") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
    }
}
