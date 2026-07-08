import SwiftUI

/// Obsidian のグラフビュー風に、フォルダのつながりを Canvas で描画するビュー。
/// - 1本指ドラッグ: ノードを掴めばノード移動(離すと初速で飛ぶ)、線の上から始めればスワイプ切断、空白なら画面パン
/// - ノードを別のノードに重ねて離すとリンクが張られる
/// - ピンチ: ズーム
/// - タップ: 選択+周囲への波紋 / リンクモード中はリンク確定
/// - ダブルタップ: ノード上なら詳細を開く、空白ならフォルダ新規作成
///
/// 実装は3ファイル構成:
/// - このファイル: 状態・シミュレーション・座標変換
/// - GraphCanvasView+Gestures.swift: ジェスチャと当たり判定
/// - GraphCanvasView+Drawing.swift: Canvas 描画
/// (ファイルをまたぐ extension から参照するため、共有メンバーは private にしない)
struct GraphCanvasView: View {
    @ObservedObject var store: GraphStore
    @ObservedObject var settings: AppSettings
    @Binding var selectedID: UUID?
    @Binding var detailID: UUID?
    @Binding var linkingFrom: UUID?
    @Binding var pan: CGSize
    @Binding var scale: CGFloat
    var searchText: String

    @State var engine = ForceLayoutEngine()
    @State var tick = 0
    @State var needsCommit = false
    @State var gestureStartScale: CGFloat?
    @State var dragState: DragState = .idle
    /// ドラッグ中ノードの吸着リンク候補
    @State var linkTargetID: UUID?
    /// スワイプ切断の軌跡(スクリーン座標)
    @State var sliceTrail: [TimedPoint] = []
    /// リンク切断時のスパーク(スクリーン座標)
    @State var cutSparks: [TimedPoint] = []
    /// 選択・フロー演出用の位相(0 〜 2π をループ)
    @State var animPhase: Double = 0
    /// リンクモード中の指の位置(プレビューライン描画用)
    @State var linkingTouchLocation: CGPoint?

    enum DragState {
        case idle
        case panning(last: CGSize)
        case draggingNode(UUID)
        case slicing(lastWorld: CGPoint)
    }

    struct TimedPoint {
        let point: CGPoint
        let time: Date
    }

    let sliceTrailLife: TimeInterval = 0.45
    let sparkLife: TimeInterval = 0.5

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
            // リンクモード中の指位置を追跡(プレビューライン用)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard linkingFrom != nil else { return }
                        linkingTouchLocation = value.location
                        tick &+= 1
                    }
                    .onEnded { _ in
                        linkingTouchLocation = nil
                    }
            )
            .onReceive(timer) { _ in advanceSimulation() }
            .onChange(of: store.links) { engine.wake() }
            .onChange(of: settings.attraction) {
                applyAttraction()
                engine.wake()
            }
            .onAppear { applyAttraction() }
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

    /// 設定の「引き合う力」を物理パラメータへ反映する。
    /// 強いほどバネが硬く・自然長が短くなり、つながったノードが近くに寄る。
    private func applyAttraction() {
        let a = CGFloat(settings.attraction)
        engine.params.springStiffness = 2.6 * a
        engine.params.springRestLength = max(50, 170 - 60 * a)
        engine.params.centerPull = 0.5 * a
    }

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

        let now = Date.now

        // 選択中・リンクモード中はアニメーション位相を更新し続ける
        if selectedID != nil || linkingFrom != nil {
            animPhase = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: .pi * 2)
            tick &+= 1
        }

        // 軌跡・スパークのフェードアウト(残っている間は再描画を続ける)
        if !sliceTrail.isEmpty {
            sliceTrail.removeAll { now.timeIntervalSince($0.time) > sliceTrailLife }
            tick &+= 1
        }
        if !cutSparks.isEmpty {
            cutSparks.removeAll { now.timeIntervalSince($0.time) > sparkLife }
            tick &+= 1
        }
    }

    // MARK: - 座標変換・サイズ

    func worldToScreen(_ p: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(
            x: (p.x + pan.width) * scale + size.width / 2,
            y: (p.y + pan.height) * scale + size.height / 2
        )
    }

    func screenToWorld(_ s: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(
            x: (s.x - size.width / 2) / scale - pan.width,
            y: (s.y - size.height / 2) / scale - pan.height
        )
    }

    /// ノード内ラベル表示時は文字が収まるようノードを少し大きくする
    var insideBoost: CGFloat {
        settings.labelStyle == .inside ? 1.3 : 1.0
    }

    func nodeRadius(_ id: UUID) -> CGFloat {
        (9 + min(12, CGFloat(store.degree(of: id)) * 2.2)) * insideBoost
    }
}
