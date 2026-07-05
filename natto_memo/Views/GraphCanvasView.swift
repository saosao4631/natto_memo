import SwiftUI

/// Obsidian のグラフビュー風に、フォルダのつながりを Canvas で描画するビュー。
/// - 1本指ドラッグ: ノードを掴めばノード移動、空白なら画面パン
/// - ピンチ: ズーム
/// - タップ: 選択 / リンクモード中はリンク確定
/// - ダブルタップ: ノード上なら詳細を開く、空白ならフォルダ新規作成
struct GraphCanvasView: View {
    @ObservedObject var store: GraphStore
    @Binding var selectedID: UUID?
    @Binding var detailID: UUID?
    @Binding var linkingFrom: UUID?
    @Binding var pan: CGSize
    @Binding var scale: CGFloat
    var searchText: String

    @State private var engine = ForceLayoutEngine()
    @State private var tick = 0
    @State private var needsCommit = false
    @State private var gestureStartScale: CGFloat?
    @State private var dragState: DragState = .idle

    private enum DragState {
        case idle
        case panning(last: CGSize)
        case draggingNode(UUID)
    }

    private let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let positions = currentPositions()

            Canvas { context, canvasSize in
                draw(in: &context, size: canvasSize, positions: positions)
            }
            .contentShape(Rectangle())
            .gesture(doubleTapGesture(size: size).exclusively(before: tapGesture(size: size)))
            .gesture(dragGesture(size: size))
            .gesture(zoomGesture)
            .onReceive(timer) { _ in advanceSimulation() }
            .onChange(of: store.links) { engine.wake() }
            .overlay(alignment: .center) {
                if store.nodes.isEmpty {
                    emptyState
                }
            }
        }
        .ignoresSafeArea()
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "circle.hexagongrid")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Theme.accent.opacity(0.8))
            Text("ダブルタップでフォルダを作成")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .allowsHitTesting(false)
    }

    // MARK: - シミュレーション

    private func currentPositions() -> [UUID: CGPoint] {
        // tick を読むことで、シミュレーションが進むたびに body / Canvas が再評価される
        _ = tick
        engine.syncBodies(ids: store.nodes.map(\.id)) { id in
            guard let node = store.node(id) else { return .zero }
            return CGPoint(x: node.x, y: node.y)
        }
        return engine.currentPositions
    }

    private func advanceSimulation() {
        if !engine.isSettled {
            engine.step(edges: store.edgePairs, dt: 1.0 / 60.0)
            needsCommit = true
            tick &+= 1
        } else if needsCommit {
            store.commitPositions(engine.currentPositions)
            needsCommit = false
        }
    }

    // MARK: - 座標変換

    private func worldToScreen(_ p: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(
            x: (p.x + pan.width) * scale + size.width / 2,
            y: (p.y + pan.height) * scale + size.height / 2
        )
    }

    private func screenToWorld(_ s: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(
            x: (s.x - size.width / 2) / scale - pan.width,
            y: (s.y - size.height / 2) / scale - pan.height
        )
    }

    private func nodeRadius(_ id: UUID) -> CGFloat {
        9 + min(12, CGFloat(store.degree(of: id)) * 2.2)
    }

    private func hitTest(screenPoint: CGPoint, size: CGSize) -> UUID? {
        var best: (id: UUID, distance: CGFloat)?
        for (id, worldPos) in engine.currentPositions {
            let sp = worldToScreen(worldPos, size: size)
            let dx = sp.x - screenPoint.x
            let dy = sp.y - screenPoint.y
            let distance = sqrt(dx * dx + dy * dy)
            let hitRange = nodeRadius(id) * scale + 16
            if distance <= hitRange && (best == nil || distance < best!.distance) {
                best = (id, distance)
            }
        }
        return best?.id
    }

    // MARK: - ジェスチャ

    private func dragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                switch dragState {
                case .idle:
                    if let id = hitTest(screenPoint: value.startLocation, size: size) {
                        dragState = .draggingNode(id)
                        engine.pin(id, at: screenToWorld(value.location, size: size))
                    } else {
                        dragState = .panning(last: value.translation)
                        pan.width += value.translation.width / scale
                        pan.height += value.translation.height / scale
                    }
                case .draggingNode(let id):
                    engine.pin(id, at: screenToWorld(value.location, size: size))
                    tick &+= 1
                case .panning(let last):
                    pan.width += (value.translation.width - last.width) / scale
                    pan.height += (value.translation.height - last.height) / scale
                    dragState = .panning(last: value.translation)
                }
            }
            .onEnded { _ in
                if case .draggingNode(let id) = dragState {
                    engine.unpin(id)
                }
                dragState = .idle
            }
    }

    private var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let base = gestureStartScale ?? scale
                gestureStartScale = base
                scale = min(max(base * value, 0.25), 3.0)
            }
            .onEnded { _ in gestureStartScale = nil }
    }

    private func tapGesture(size: CGSize) -> some Gesture {
        SpatialTapGesture()
            .onEnded { value in
                if let id = hitTest(screenPoint: value.location, size: size) {
                    if let from = linkingFrom {
                        store.linkNodes(parent: from, child: id)
                        linkingFrom = nil
                        engine.wake()
                    } else {
                        selectedID = (selectedID == id) ? nil : id
                    }
                } else {
                    if linkingFrom != nil {
                        linkingFrom = nil
                    } else {
                        selectedID = nil
                    }
                }
            }
    }

    private func doubleTapGesture(size: CGSize) -> some Gesture {
        SpatialTapGesture(count: 2)
            .onEnded { value in
                if let id = hitTest(screenPoint: value.location, size: size) {
                    detailID = id
                } else {
                    let world = screenToWorld(value.location, size: size)
                    let node = store.addNode(title: "新しいフォルダ", at: world, parent: selectedID)
                    selectedID = node.id
                    engine.wake()
                }
            }
    }

    // MARK: - 描画

    private func draw(in context: inout GraphicsContext, size: CGSize, positions: [UUID: CGPoint]) {
        let searchMatches = store.matches(query: searchText)
        let searchActive = !searchText.trimmingCharacters(in: .whitespaces).isEmpty
        let neighborIDs = selectedID.map { store.neighbors(of: $0) } ?? []

        func nodeAlpha(_ id: UUID) -> CGFloat {
            if searchActive { return searchMatches.contains(id) ? 1.0 : 0.12 }
            guard let selectedID else { return 1.0 }
            if id == selectedID || neighborIDs.contains(id) { return 1.0 }
            return 0.22
        }

        // エッジ
        for link in store.links {
            guard let a = positions[link.from], let b = positions[link.to] else { continue }
            let pa = worldToScreen(a, size: size)
            let pb = worldToScreen(b, size: size)
            var path = Path()
            path.move(to: pa)
            path.addLine(to: pb)

            let touchesSelection = selectedID != nil && (link.from == selectedID || link.to == selectedID)
            let alpha = min(nodeAlpha(link.from), nodeAlpha(link.to))
            if touchesSelection {
                context.stroke(path, with: .color(Theme.accent.opacity(0.85)), lineWidth: 1.6)
            } else {
                context.stroke(path, with: .color(Theme.edge.opacity(0.16 * alpha + 0.03)), lineWidth: 1.0)
            }
        }

        // ノード
        for node in store.nodes {
            guard let worldPos = positions[node.id] else { continue }
            let sp = worldToScreen(worldPos, size: size)
            let r = nodeRadius(node.id) * scale
            let color = Theme.nodeColor(node.colorIndex)
            let alpha = nodeAlpha(node.id)
            let rect = CGRect(x: sp.x - r, y: sp.y - r, width: r * 2, height: r * 2)

            // グロー(発光)
            var glow = context
            glow.addFilter(.blur(radius: r * 0.55))
            glow.fill(
                Path(ellipseIn: rect.insetBy(dx: -r * 0.35, dy: -r * 0.35)),
                with: .color(color.opacity(0.55 * alpha))
            )

            // 本体
            context.fill(Path(ellipseIn: rect), with: .color(color.opacity(alpha)))

            // 選択リング
            if node.id == selectedID {
                context.stroke(
                    Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)),
                    with: .color(.white.opacity(0.9)),
                    lineWidth: 1.8
                )
            }

            // リンクモードの起点は破線リングで示す
            if node.id == linkingFrom {
                context.stroke(
                    Path(ellipseIn: rect.insetBy(dx: -8, dy: -8)),
                    with: .color(Theme.accent),
                    style: StrokeStyle(lineWidth: 1.6, dash: [5, 4])
                )
            }

            // 検索ヒットのリング
            if searchActive && searchMatches.contains(node.id) {
                context.stroke(
                    Path(ellipseIn: rect.insetBy(dx: -5, dy: -5)),
                    with: .color(Theme.accent.opacity(0.9)),
                    lineWidth: 1.5
                )
            }

            // ラベル(ズームインで表示)
            if scale > 0.45 {
                let labelAlpha = min(1.0, (scale - 0.45) * 3.0) * alpha
                let title = node.title.isEmpty ? "無題" : node.title
                context.draw(
                    Text(title)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.label.opacity(labelAlpha)),
                    at: CGPoint(x: sp.x, y: sp.y + r + 13)
                )
            }
        }
    }
}
