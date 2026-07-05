import SwiftUI

/// Obsidian のグラフビュー風に、フォルダのつながりを Canvas で描画するビュー。
/// - 1本指ドラッグ: ノードを掴めばノード移動(離すと初速で飛ぶ)、線の上から始めればスワイプ切断、空白なら画面パン
/// - ノードを別のノードに重ねて離すとリンクが張られる
/// - ピンチ: ズーム
/// - タップ: 選択+周囲への波紋 / リンクモード中はリンク確定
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
    /// ドラッグ中ノードの吸着リンク候補
    @State private var linkTargetID: UUID?
    /// スワイプ切断の軌跡(スクリーン座標)
    @State private var sliceTrail: [TimedPoint] = []
    /// リンク切断時のスパーク(スクリーン座標)
    @State private var cutSparks: [TimedPoint] = []

    private enum DragState {
        case idle
        case panning(last: CGSize)
        case draggingNode(UUID)
        case slicing(lastWorld: CGPoint)
    }

    private struct TimedPoint {
        let point: CGPoint
        let time: Date
    }

    private let sliceTrailLife: TimeInterval = 0.45
    private let sparkLife: TimeInterval = 0.5

    private let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let positions = currentPositions()

            Canvas { context, canvasSize in
                draw(in: &context, size: canvasSize, positions: positions)
            }
            .overlay { nodeMarkers(positions: positions, size: size) }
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

    /// UIテストがノードの画面座標を取得するための不可視マーカー(テスト起動時のみ)
    @ViewBuilder
    private func nodeMarkers(positions: [UUID: CGPoint], size: CGSize) -> some View {
        if CommandLine.arguments.contains("-uitest-reset") {
            ZStack {
                ForEach(store.nodes) { node in
                    if let p = positions[node.id] {
                        Color.clear
                            .frame(width: 10, height: 10)
                            .accessibilityElement(children: .ignore)
                            .accessibilityIdentifier("node-\(node.title)")
                            .position(worldToScreen(p, size: size))
                    }
                }
            }
            .allowsHitTesting(false)
        }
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

        // 軌跡・スパークのフェードアウト(残っている間は再描画を続ける)
        let now = Date.now
        if !sliceTrail.isEmpty {
            sliceTrail.removeAll { now.timeIntervalSince($0.time) > sliceTrailLife }
            tick &+= 1
        }
        if !cutSparks.isEmpty {
            cutSparks.removeAll { now.timeIntervalSince($0.time) > sparkLife }
            tick &+= 1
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

    /// 線(エッジ)の近くから始まったドラッグか(スワイプ切断の開始判定)
    private func edgeHit(screenPoint: CGPoint, size: CGSize) -> Bool {
        let positions = engine.currentPositions
        for link in store.links {
            guard let a = positions[link.from], let b = positions[link.to] else { continue }
            let sa = worldToScreen(a, size: size)
            let sb = worldToScreen(b, size: size)
            if GraphGeometry.distance(from: screenPoint, toSegment: sa, sb) < 16 {
                return true
            }
        }
        return false
    }

    /// 指の移動線分が横切った(または十分近づいた)リンクを切断する
    private func cutEdges(from a: CGPoint, to b: CGPoint, size: CGSize) {
        guard a != b else { return }
        let threshold = 10 / scale
        let positions = engine.currentPositions
        for link in store.links {
            guard let pa = positions[link.from], let pb = positions[link.to] else { continue }
            if GraphGeometry.distanceBetweenSegments(a, b, pa, pb) < threshold {
                store.unlink(link.id)
                Haptics.rigid()
                let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                cutSparks.append(TimedPoint(point: worldToScreen(mid, size: size), time: .now))
            }
        }
    }

    /// ドラッグ中ノードの吸着リンク候補(重なり距離内・未リンクの相手)
    private func snapTarget(for draggedID: UUID, size: CGSize) -> UUID? {
        guard let dragPos = engine.position(of: draggedID) else { return nil }
        var best: (id: UUID, distance: CGFloat)?
        for (id, pos) in engine.currentPositions where id != draggedID {
            let d = hypot(pos.x - dragPos.x, pos.y - dragPos.y)
            let snapRange = nodeRadius(id) + nodeRadius(draggedID) + 14
            if d < snapRange && (best == nil || d < best!.distance) {
                best = (id, d)
            }
        }
        guard let best else { return nil }
        // すでに繋がっている相手には吸着しない
        return store.neighbors(of: draggedID).contains(best.id) ? nil : best.id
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
                        Haptics.light()
                    } else if edgeHit(screenPoint: value.startLocation, size: size) {
                        // 線の上からドラッグを始めたらスワイプ切断モード。
                        // 高速なドラッグでは onChanged が数回しか来ないため、
                        // 最初の移動区間もここで切断判定する。
                        let startWorld = screenToWorld(value.startLocation, size: size)
                        let nowWorld = screenToWorld(value.location, size: size)
                        cutEdges(from: startWorld, to: nowWorld, size: size)
                        dragState = .slicing(lastWorld: nowWorld)
                        sliceTrail = [
                            TimedPoint(point: value.startLocation, time: .now),
                            TimedPoint(point: value.location, time: .now),
                        ]
                    } else {
                        dragState = .panning(last: value.translation)
                        pan.width += value.translation.width / scale
                        pan.height += value.translation.height / scale
                    }
                case .draggingNode(let id):
                    engine.pin(id, at: screenToWorld(value.location, size: size))
                    let target = snapTarget(for: id, size: size)
                    if target != linkTargetID, target != nil {
                        Haptics.light()
                    }
                    linkTargetID = target
                    tick &+= 1
                case .slicing(let lastWorld):
                    let world = screenToWorld(value.location, size: size)
                    cutEdges(from: lastWorld, to: world, size: size)
                    sliceTrail.append(TimedPoint(point: value.location, time: .now))
                    dragState = .slicing(lastWorld: world)
                    tick &+= 1
                case .panning(let last):
                    pan.width += (value.translation.width - last.width) / scale
                    pan.height += (value.translation.height - last.height) / scale
                    dragState = .panning(last: value.translation)
                }
            }
            .onEnded { value in
                if case .draggingNode(let id) = dragState {
                    if let targetID = linkTargetID {
                        // 重ねて離す → リンク成立(相手が親になる)
                        if store.linkNodes(parent: targetID, child: id) {
                            Haptics.medium()
                        }
                        engine.release(id, velocity: .zero)
                    } else {
                        // フリックの勢いを初速にして投げる
                        let current = screenToWorld(value.location, size: size)
                        let predicted = screenToWorld(value.predictedEndLocation, size: size)
                        let velocity = CGVector(
                            dx: (predicted.x - current.x) * 4,
                            dy: (predicted.y - current.y) * 4
                        )
                        engine.release(id, velocity: velocity)
                    }
                }
                linkTargetID = nil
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
                        // つつくと周囲のノードが波紋のように押される
                        if let position = engine.position(of: id) {
                            engine.applyImpulse(at: position, strength: 70, radius: 180, excluding: id)
                        }
                        Haptics.light()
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
                    // 生まれた場所の周囲を少し押しのける(ポップ演出)
                    engine.applyImpulse(at: world, strength: 90, radius: 150, excluding: node.id)
                    Haptics.medium()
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

        drawSnapHighlight(in: &context, size: size, positions: positions)
        drawSliceTrail(in: &context)
        drawCutSparks(in: &context)
    }

    /// ドラッグ中ノードが吸着圏内に入ったときのリンク予告表示
    private func drawSnapHighlight(in context: inout GraphicsContext, size: CGSize, positions: [UUID: CGPoint]) {
        guard case .draggingNode(let draggedID) = dragState,
              let targetID = linkTargetID,
              let draggedPos = positions[draggedID],
              let targetPos = positions[targetID]
        else { return }

        let pa = worldToScreen(draggedPos, size: size)
        let pb = worldToScreen(targetPos, size: size)

        var line = Path()
        line.move(to: pa)
        line.addLine(to: pb)
        context.stroke(
            line,
            with: .color(Theme.accent.opacity(0.9)),
            style: StrokeStyle(lineWidth: 2, dash: [6, 5])
        )

        let r = nodeRadius(targetID) * scale + 8
        context.stroke(
            Path(ellipseIn: CGRect(x: pb.x - r, y: pb.y - r, width: r * 2, height: r * 2)),
            with: .color(Theme.accent.opacity(0.9)),
            lineWidth: 2
        )
    }

    /// スワイプ切断の軌跡(古い点ほど薄くなる)
    private func drawSliceTrail(in context: inout GraphicsContext) {
        guard sliceTrail.count > 1 else { return }
        let now = Date.now
        for index in 1..<sliceTrail.count {
            let a = sliceTrail[index - 1]
            let b = sliceTrail[index]
            let age = now.timeIntervalSince(b.time)
            let alpha = max(0, 1 - age / sliceTrailLife)
            var segment = Path()
            segment.move(to: a.point)
            segment.addLine(to: b.point)

            var glow = context
            glow.addFilter(.blur(radius: 4))
            glow.stroke(segment, with: .color(Theme.accent.opacity(0.7 * alpha)), lineWidth: 6)
            context.stroke(
                segment,
                with: .color(.white.opacity(0.9 * alpha)),
                style: StrokeStyle(lineWidth: 2, lineCap: .round)
            )
        }
    }

    /// リンク切断地点のスパーク(広がって消えるリング)
    private func drawCutSparks(in context: inout GraphicsContext) {
        let now = Date.now
        for spark in cutSparks {
            let t = min(1, now.timeIntervalSince(spark.time) / sparkLife)
            let radius = 8 + 26 * t
            let alpha = (1 - t) * 0.9
            let rect = CGRect(
                x: spark.point.x - radius,
                y: spark.point.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            context.stroke(Path(ellipseIn: rect), with: .color(Theme.accent.opacity(alpha)), lineWidth: 2)
            let core = CGRect(x: spark.point.x - 3, y: spark.point.y - 3, width: 6, height: 6)
            context.fill(Path(ellipseIn: core), with: .color(.white.opacity(alpha)))
        }
    }
}
