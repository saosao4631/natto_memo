import SwiftUI

/// 左からスライドする全メモ一覧パネル。
/// 一覧内の検索・並び替えと、全メモの Markdown 共有(エクスポート)ができる。
struct SideListView: View {
    @ObservedObject var store: GraphStore
    /// 行タップ: そのノードへカメラジャンプ
    var onSelect: (FolderNode) -> Void
    /// 編集ボタン: 詳細シートを開く
    var onEdit: (FolderNode) -> Void
    var onClose: () -> Void

    @State private var query = ""
    @State private var sort: SortOrder = .updated

    enum SortOrder: String, CaseIterable, Identifiable {
        case updated
        case title
        case links

        var id: String { rawValue }

        var label: String {
            switch self {
            case .updated: return "更新が新しい順"
            case .title: return "名前順"
            case .links: return "リンクが多い順"
            }
        }
    }

    private var visibleNodes: [FolderNode] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let filtered: [FolderNode]
        if trimmed.isEmpty {
            filtered = store.nodes
        } else {
            let hits = store.matches(query: trimmed)
            filtered = store.nodes.filter { hits.contains($0.id) }
        }
        switch sort {
        case .updated:
            return filtered.sorted { $0.updatedAt > $1.updatedAt }
        case .title:
            return filtered.sorted {
                ($0.title.isEmpty ? "無題" : $0.title)
                    .localizedStandardCompare($1.title.isEmpty ? "無題" : $1.title) == .orderedAscending
            }
        case .links:
            return filtered.sorted { store.degree(of: $0.id) > store.degree(of: $1.id) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            controls
            if store.nodes.isEmpty {
                Text("まだフォルダがありません")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(16)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(visibleNodes) { node in
                            row(node)
                        }
                        if visibleNodes.isEmpty {
                            Text("見つかりません")
                                .font(.system(.caption, design: .rounded))
                                .foregroundStyle(.secondary)
                                .padding(.top, 20)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 16)
                }
            }
        }
        .frame(maxHeight: .infinity)
        .background(.ultraThinMaterial, ignoresSafeAreaEdges: .all)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("メモ一覧")
                .font(.system(.headline, design: .rounded))
            Text("\(store.nodes.count)")
                .font(.system(.caption, design: .rounded).weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            ShareLink(item: store.exportMarkdown()) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("全メモをMarkdownで共有")
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel("メモ一覧を閉じる")
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("一覧を絞り込む", text: $query)
                    .font(.system(.caption, design: .rounded))
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("絞り込みをクリア")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(0.05), in: Capsule())

            Menu {
                Picker("並び替え", selection: $sort) {
                    ForEach(SortOrder.allCases) { order in
                        Text(order.label).tag(order)
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .background(Color.primary.opacity(0.05), in: Circle())
            }
            .accessibilityLabel("並び替え")
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    private func row(_ node: FolderNode) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                onSelect(node)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Circle()
                        .fill(Theme.nodeColor(node.colorIndex))
                        .frame(width: 10, height: 10)
                        .padding(.top, 4)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(node.title.isEmpty ? "無題" : node.title)
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if !node.note.isEmpty {
                            Text(node.note)
                                .font(.system(.caption, design: .rounded))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Text("リンク \(store.degree(of: node.id))")
                            .font(.system(.caption2, design: .rounded))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)

            Button {
                onEdit(node)
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("「\(node.title.isEmpty ? "無題" : node.title)」を編集")
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
    }
}
