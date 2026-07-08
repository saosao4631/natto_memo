import SwiftUI

/// フォルダの詳細編集シート。タイトル・メモ・カラー・子フォルダを扱う。
struct NodeDetailSheet: View {
    @ObservedObject var store: GraphStore
    let nodeID: UUID
    @Binding var detailID: UUID?
    @Binding var selectedID: UUID?

    @Environment(\.dismiss) private var dismiss
    @State private var showDeleteConfirm = false
    @FocusState private var titleFocused: Bool

    private var node: FolderNode? { store.node(nodeID) }

    var body: some View {
        NavigationStack {
            if let node {
                content(for: node)
                    .navigationTitle("フォルダ")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完了") { dismiss() }
                                .fontWeight(.semibold)
                        }
                    }
            } else {
                // ノードが消えたら閉じる
                Color.clear.onAppear { dismiss() }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(.ultraThinMaterial)
    }

    private func content(for node: FolderNode) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // タイトル
                TextField(
                    "フォルダ名",
                    text: Binding(
                        get: { store.node(nodeID)?.title ?? "" },
                        set: { store.updateNode(nodeID, title: $0) }
                    )
                )
                .font(.system(.title2, design: .rounded).weight(.bold))
                .textFieldStyle(.plain)
                .focused($titleFocused)
                .task {
                    // 新規作成(タイトル未入力)ならすぐ入力できるようフォーカスする。
                    // シートの表示アニメーション完了を待たないとフォーカスが外れるため少し遅らせる。
                    guard node.title.isEmpty else { return }
                    try? await Task.sleep(nanoseconds: 550_000_000)
                    titleFocused = true
                }

                // カラー
                HStack(spacing: 12) {
                    ForEach(Theme.palette.indices, id: \.self) { index in
                        Button {
                            store.updateNode(nodeID, colorIndex: index)
                        } label: {
                            Circle()
                                .fill(Theme.palette[index])
                                .frame(width: 26, height: 26)
                                .overlay {
                                    if node.colorIndex == index {
                                        Circle().strokeBorder(.primary, lineWidth: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("カラー \(Theme.paletteNames[index])")
                        .accessibilityAddTraits(node.colorIndex == index ? .isSelected : [])
                    }
                }

                // メモ
                VStack(alignment: .leading, spacing: 8) {
                    sectionLabel("メモ")
                    TextEditor(
                        text: Binding(
                            get: { store.node(nodeID)?.note ?? "" },
                            set: { store.updateNode(nodeID, note: $0) }
                        )
                    )
                    .font(.system(.body, design: .rounded))
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 120)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                }

                // 親フォルダ
                let parents = store.parents(of: nodeID)
                if !parents.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        sectionLabel("親フォルダ")
                        ForEach(parents) { parent in
                            folderRow(parent)
                        }
                    }
                }

                // 子フォルダ
                VStack(alignment: .leading, spacing: 8) {
                    sectionLabel("子フォルダ")
                    let children = store.children(of: nodeID)
                    ForEach(children) { child in
                        folderRow(child)
                    }
                    Button {
                        let point = CGPoint(x: node.x + 60, y: node.y + 60)
                        let child = store.addNode(title: "", at: point, parent: nodeID)
                        detailID = child.id
                        selectedID = child.id
                    } label: {
                        Label("子フォルダを追加", systemImage: "plus.circle.fill")
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    }
                    .tint(Theme.accent)
                    .padding(.top, 2)
                }

                // 削除
                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("このフォルダを削除", systemImage: "trash")
                        .font(.system(.subheadline, design: .rounded))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .padding(.top, 8)
                .confirmationDialog(
                    "「\(node.title.isEmpty ? "無題" : node.title)」を削除しますか?",
                    isPresented: $showDeleteConfirm,
                    titleVisibility: .visible
                ) {
                    Button("削除", role: .destructive) {
                        dismiss()
                        selectedID = nil
                        store.deleteNode(nodeID)
                    }
                } message: {
                    Text("リンクも一緒に削除されます。子フォルダ自体は残ります。")
                }

                // 作成・更新日時
                Text("作成 \(node.createdAt.formatted(date: .abbreviated, time: .shortened))・更新 \(node.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .padding(20)
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(.caption, design: .rounded).weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
    }

    private func folderRow(_ folder: FolderNode) -> some View {
        Button {
            detailID = folder.id
            selectedID = folder.id
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(Theme.nodeColor(folder.colorIndex))
                    .frame(width: 10, height: 10)
                Text(folder.title.isEmpty ? "無題" : folder.title)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}
