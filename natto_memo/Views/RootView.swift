import SwiftUI

/// アプリのルート。グラフキャンバスの上にツールバー・検索・選択カードを重ねる。
struct RootView: View {
    @StateObject private var store = GraphStore()

    @State private var selectedID: UUID?
    @State private var detailID: UUID?
    @State private var linkingFrom: UUID?
    @State private var searchText = ""
    @State private var isSearching = false
    @State private var pan: CGSize = .zero
    @State private var scale: CGFloat = 1.0

    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            backgroundLayer

            GraphCanvasView(
                store: store,
                selectedID: $selectedID,
                detailID: $detailID,
                linkingFrom: $linkingFrom,
                pan: $pan,
                scale: $scale,
                searchText: searchText
            )

            VStack(spacing: 0) {
                topBar
                if linkingFrom != nil {
                    linkingBanner
                }
                Spacer()
                if let id = selectedID, let node = store.node(id) {
                    selectionCard(node)
                }
            }
            .padding(.horizontal, 16)
        }
        .preferredColorScheme(.dark)
        .overlay(alignment: .bottomTrailing) {
            // UIテストからリンク本数を検証するためのマーカー(テスト起動時のみ)
            if CommandLine.arguments.contains("-uitest-reset") {
                Text("\(store.links.count)")
                    .font(.system(size: 4))
                    .opacity(0.02)
                    .accessibilityIdentifier("link-count")
            }
        }
        .sheet(item: sheetBinding) { item in
            NodeDetailSheet(
                store: store,
                nodeID: item.id,
                detailID: $detailID,
                selectedID: $selectedID
            )
        }
    }

    private var sheetBinding: Binding<SheetItem?> {
        Binding(
            get: { detailID.map(SheetItem.init) },
            set: { detailID = $0?.id }
        )
    }

    private struct SheetItem: Identifiable {
        let id: UUID
    }

    // MARK: - 背景

    private var backgroundLayer: some View {
        ZStack {
            Theme.background
            RadialGradient(
                colors: [Theme.backgroundGlow.opacity(0.9), .clear],
                center: .center,
                startRadius: 0,
                endRadius: 500
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - トップバー

    private var topBar: some View {
        HStack(spacing: 10) {
            if !isSearching {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 9, height: 9)
                        .shadow(color: Theme.accent.opacity(0.8), radius: 5)
                    Text("natto")
                        .font(.system(.title3, design: .rounded).weight(.bold))
                    Text("memo")
                        .font(.system(.title3, design: .rounded).weight(.light))
                        .foregroundStyle(.secondary)
                }
                .transition(.opacity)
                Spacer()
            }

            if isSearching {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("フォルダを検索", text: $searchText)
                        .font(.system(.subheadline, design: .rounded))
                        .focused($searchFocused)
                        .submitLabel(.search)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.ultraThinMaterial, in: Capsule())
                .transition(.move(edge: .trailing).combined(with: .opacity))

                Button("キャンセル") {
                    withAnimation(.snappy) {
                        isSearching = false
                        searchText = ""
                    }
                }
                .font(.system(.subheadline, design: .rounded))
                .tint(Theme.accent)
            } else {
                circleButton(systemImage: "magnifyingglass") {
                    withAnimation(.snappy) { isSearching = true }
                    searchFocused = true
                }
                .accessibilityIdentifier("search-button")
                circleButton(systemImage: "scope") {
                    withAnimation(.smooth) { fitToContent() }
                }
                .accessibilityIdentifier("fit-button")
                circleButton(systemImage: "plus") {
                    let node = store.addNode(
                        title: "新しいフォルダ",
                        at: CGPoint(x: -pan.width, y: -pan.height)
                    )
                    selectedID = node.id
                    detailID = node.id
                }
                .accessibilityIdentifier("add-button")
            }
        }
        .padding(.top, 8)
    }

    private func circleButton(systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 38, height: 38)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
    }

    /// 全ノードが収まるようにカメラを合わせる
    private func fitToContent() {
        guard !store.nodes.isEmpty else {
            pan = .zero
            scale = 1.0
            return
        }
        let xs = store.nodes.map(\.x)
        let ys = store.nodes.map(\.y)
        let minX = xs.min()!, maxX = xs.max()!
        let minY = ys.min()!, maxY = ys.max()!
        let centerX = (minX + maxX) / 2
        let centerY = (minY + maxY) / 2
        pan = CGSize(width: -centerX, height: -centerY)

        let screen = UIScreen.main.bounds.size
        let spanX = max(maxX - minX, 1) + 160
        let spanY = max(maxY - minY, 1) + 240
        scale = min(max(min(screen.width / spanX, screen.height / spanY), 0.25), 1.6)
    }

    // MARK: - リンクモードバナー

    private var linkingBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "link")
                .font(.caption)
            Text("リンク先のフォルダをタップ")
                .font(.system(.caption, design: .rounded).weight(.semibold))
            Button {
                linkingFrom = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.accent.opacity(0.85), in: Capsule())
        .padding(.top, 12)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: - 選択カード

    private func selectionCard(_ node: FolderNode) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(Theme.nodeColor(node.colorIndex))
                    .frame(width: 12, height: 12)
                    .shadow(color: Theme.nodeColor(node.colorIndex).opacity(0.8), radius: 4)
                Text(node.title.isEmpty ? "無題" : node.title)
                    .font(.system(.headline, design: .rounded))
                    .lineLimit(1)
                Spacer()
                Text("リンク \(store.degree(of: node.id))")
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            if !node.note.isEmpty {
                Text(node.note)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                cardButton("開く", systemImage: "folder") {
                    detailID = node.id
                }
                cardButton("子を追加", systemImage: "plus") {
                    let point = CGPoint(x: node.x + 60, y: node.y + 60)
                    let child = store.addNode(title: "新しいフォルダ", at: point, parent: node.id)
                    selectedID = child.id
                }
                cardButton("リンク", systemImage: "link") {
                    withAnimation(.snappy) { linkingFrom = node.id }
                }
                Spacer()
            }
        }
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(.white.opacity(0.08))
        }
        .padding(.bottom, 10)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .animation(.snappy, value: selectedID)
    }

    private func cardButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(.caption, design: .rounded).weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    RootView()
}
