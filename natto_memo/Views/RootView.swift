import SwiftUI

/// アプリのルート。グラフキャンバスの上にツールバー・検索・選択カードを重ねる。
struct RootView: View {
    @StateObject private var store = GraphStore()
    @StateObject private var settings = AppSettings()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hasSeenGestureGuide") private var hasSeenGestureGuide = false

    @State private var selectedID: UUID?
    @State private var detailID: UUID?
    @State private var linkingFrom: UUID?
    @State private var searchText = ""
    @State private var isSearching = false
    @State private var pan: CGSize = .zero
    @State private var scale: CGFloat = 1.0
    @State private var showGuide = false
    @State private var showSettings = false
    @State private var showList = false
    /// 検索ヒットを順に巡回するためのインデックス
    @State private var matchJumpIndex = 0

    @FocusState private var searchFocused: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                backgroundLayer

                GraphCanvasView(
                    store: store,
                    settings: settings,
                    selectedID: $selectedID,
                    detailID: $detailID,
                    linkingFrom: $linkingFrom,
                    pan: $pan,
                    scale: $scale,
                    searchText: searchText
                )

                VStack(spacing: 0) {
                    topBar(size: geo.size)
                    if linkingFrom != nil {
                        linkingBanner
                    }
                    if isSearching {
                        searchResultBar
                    }
                    Spacer()
                    if let undo = store.pendingUndo {
                        undoToast(undo)
                    }
                    if let id = selectedID, let node = store.node(id) {
                        selectionCard(node)
                    }
                }
                .padding(.horizontal, 16)
                .animation(.snappy, value: store.pendingUndo)

                // サイドリスト(全メモ一覧)
                if showList {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.snappy) { showList = false }
                        }
                        .transition(.opacity)
                    HStack(spacing: 0) {
                        SideListView(
                            store: store,
                            onSelect: { node in
                                withAnimation(.snappy) { showList = false }
                                selectedID = node.id
                                focusCamera(on: node)
                            },
                            onEdit: { node in
                                withAnimation(.snappy) { showList = false }
                                selectedID = node.id
                                detailID = node.id
                            },
                            onClose: {
                                withAnimation(.snappy) { showList = false }
                            }
                        )
                        .frame(width: min(320, geo.size.width * 0.82))
                        Spacer()
                    }
                    .transition(.move(edge: .leading))
                }
            }
        }
        .preferredColorScheme(settings.colorScheme)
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
            .preferredColorScheme(settings.colorScheme)
        }
        .sheet(isPresented: $showGuide) {
            GestureGuideSheet()
                .preferredColorScheme(settings.colorScheme)
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet(settings: settings)
                .preferredColorScheme(settings.colorScheme)
        }
        .onChange(of: scenePhase) {
            // デバウンス保存の待ち時間中に離脱してもデータを失わないよう即時保存
            if scenePhase == .background || scenePhase == .inactive {
                store.saveNow()
            }
        }
        .onChange(of: searchText) {
            matchJumpIndex = 0
        }
        .onAppear {
            if !hasSeenGestureGuide && !CommandLine.arguments.contains("-uitest-reset") {
                showGuide = true
                hasSeenGestureGuide = true
            }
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

    @ViewBuilder
    private var backgroundLayer: some View {
        ZStack {
            switch settings.backgroundStyle {
            case .dark:
                Theme.background
                RadialGradient(
                    colors: [Theme.backgroundGlow.opacity(0.9), .clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: 500
                )
            case .light:
                Theme.backgroundLight
                RadialGradient(
                    colors: [Color.white.opacity(0.8), .clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: 500
                )
            case .image:
                Theme.background
                if let image = settings.backgroundImage {
                    Color.black
                        .overlay {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                        }
                        .clipped()
                    // ノードとラベルの視認性を保つためのスクリム
                    Color.black.opacity(0.35)
                }
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - トップバー

    private func topBar(size: CGSize) -> some View {
        HStack(spacing: 8) {
            if !isSearching {
                circleButton(systemImage: "sidebar.leading", label: "メモ一覧") {
                    withAnimation(.snappy) { showList = true }
                }
                .accessibilityIdentifier("list-button")
                HStack(spacing: 5) {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 9, height: 9)
                        .shadow(color: Theme.accent.opacity(0.8), radius: 5)
                    Text("natto")
                        .font(.system(.headline, design: .rounded).weight(.bold))
                    Text("memo")
                        .font(.system(.headline, design: .rounded).weight(.light))
                        .foregroundStyle(.secondary)
                }
                .fixedSize()
                .transition(.opacity)
                Spacer(minLength: 0)
            }

            if isSearching {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("フォルダを検索", text: $searchText)
                        .font(.system(.subheadline, design: .rounded))
                        .focused($searchFocused)
                        .submitLabel(.search)
                        .onSubmit { jumpToNextMatch() }
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityLabel("検索語をクリア")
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
                circleButton(systemImage: "gearshape", label: "設定") {
                    showSettings = true
                }
                .accessibilityIdentifier("settings-button")
                circleButton(systemImage: "magnifyingglass", label: "検索") {
                    withAnimation(.snappy) { isSearching = true }
                    searchFocused = true
                }
                .accessibilityIdentifier("search-button")
                circleButton(systemImage: "scope", label: "全体を表示") {
                    withAnimation(.smooth) { fitToContent(in: size) }
                }
                .accessibilityIdentifier("fit-button")
                circleButton(systemImage: "plus", label: "フォルダを追加") {
                    // 画面中央(ワールド座標)に作成
                    createAndEdit(at: CGPoint(x: -pan.width, y: -pan.height))
                }
                .accessibilityIdentifier("add-button")
            }
        }
        .padding(.top, 8)
    }

    private func circleButton(systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 38, height: 38)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// 全ノードが収まるようにカメラを合わせる
    private func fitToContent(in size: CGSize) {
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

        let spanX = max(maxX - minX, 1) + 160
        let spanY = max(maxY - minY, 1) + 240
        scale = min(max(min(size.width / spanX, size.height / spanY), 0.25), 1.6)
    }

    // MARK: - 検索結果バー

    @ViewBuilder
    private var searchResultBar: some View {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            let count = store.matches(query: query).count
            HStack(spacing: 10) {
                Text(count > 0 ? "\(count)件ヒット" : "見つかりません")
                    .font(.system(.caption, design: .rounded).weight(.semibold))
                    .foregroundStyle(count > 0 ? .primary : .secondary)
                if count > 0 {
                    Button {
                        jumpToNextMatch()
                    } label: {
                        Label("移動", systemImage: "arrow.forward.circle.fill")
                            .font(.system(.caption, design: .rounded).weight(.semibold))
                    }
                    .tint(Theme.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.top, 10)
            .transition(.move(edge: .top).combined(with: .opacity))
            .animation(.snappy, value: count)
        }
    }

    /// 検索ヒットへカメラを移動する。呼ぶたびに次のヒットへ巡回する。
    private func jumpToNextMatch() {
        let matchedIDs = store.matches(query: searchText)
        let matched = store.nodes.filter { matchedIDs.contains($0.id) }
        guard !matched.isEmpty else { return }
        let node = matched[matchJumpIndex % matched.count]
        matchJumpIndex += 1
        focusCamera(on: node)
    }

    /// 指定ノードへカメラを移動する
    private func focusCamera(on node: FolderNode) {
        withAnimation(.smooth) {
            pan = CGSize(width: -node.x, height: -node.y)
            scale = max(scale, 0.9)
        }
    }

    /// 新規フォルダを作って選択し、すぐ名前を入力できるよう詳細シートを開く
    private func createAndEdit(at point: CGPoint, parent: UUID? = nil) {
        let node = store.addNode(title: "", at: point, parent: parent)
        selectedID = node.id
        detailID = node.id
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
            .accessibilityLabel("リンクモードを終了")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.accent.opacity(0.85), in: Capsule())
        .padding(.top, 12)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: - 取り消しトースト

    private func undoToast(_ undo: GraphStore.PendingUndo) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.uturn.backward.circle")
                .foregroundStyle(.secondary)
            Text(undo.label)
                .font(.system(.caption, design: .rounded).weight(.semibold))
                .lineLimit(1)
            Button("元に戻す") {
                withAnimation(.snappy) { store.undo() }
            }
            .font(.system(.caption, design: .rounded).weight(.bold))
            .tint(Theme.accent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule().strokeBorder(.primary.opacity(0.08))
        }
        .padding(.bottom, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task(id: undo.id) {
            // 一定時間で自動的に消える(取り消し操作でキャンセルされたら何もしない)
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { store.clearUndo() }
        }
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
                    createAndEdit(at: CGPoint(x: node.x + 60, y: node.y + 60), parent: node.id)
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
                .strokeBorder(.primary.opacity(0.08))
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
                .background(Color.primary.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    RootView()
}
