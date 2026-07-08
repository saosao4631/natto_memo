import SwiftUI

/// GraphCanvasView の Canvas 描画。毎フレーム、レイヤー順に描き直す(即時モード)。
/// 描画順: ドットグリッド → エッジ → リンクプレビュー → ノード(グロー/本体/リング/ラベル)
///        → 吸着予告 → 切断軌跡 → スパーク
extension GraphCanvasView {

    /// キャンバスの線・ラベルの基調色(ライト背景では黒)
    var ink: Color {
        settings.usesDarkInk ? .black : .white
    }

    /// 1フレーム分の描画で共有する減光情報。
    /// 検索中は非ヒットを、選択中は非隣接を薄くする。
    struct DimInfo {
        let searchMatches: Set<UUID>
        let searchActive: Bool
        let selectedID: UUID?
        let neighborIDs: Set<UUID>

        func alpha(_ id: UUID) -> CGFloat {
            if searchActive { return searchMatches.contains(id) ? 1.0 : 0.12 }
            guard let selectedID else { return 1.0 }
            if id == selectedID || neighborIDs.contains(id) { return 1.0 }
            return 0.22
        }
    }

    func draw(in context: inout GraphicsContext, size: CGSize, positions: [UUID: CGPoint]) {
        drawDotGrid(in: &context, size: size)

        let dim = DimInfo(
            searchMatches: store.matches(query: searchText),
            searchActive: !searchText.trimmingCharacters(in: .whitespaces).isEmpty,
            selectedID: selectedID,
            neighborIDs: selectedID.map { store.neighbors(of: $0) } ?? []
        )

        drawEdges(in: &context, size: size, positions: positions, dim: dim)
        drawLinkingPreview(in: &context, size: size, positions: positions)
        drawNodes(in: &context, size: size, positions: positions, dim: dim)
        drawSnapHighlight(in: &context, size: size, positions: positions)
        drawSliceTrail(in: &context)
        drawCutSparks(in: &context)
    }

    // MARK: - 形状ヘルパー

    /// 設定されたノード形状のパス。radius は形の基準半径(円のときの半径)。
    func nodePath(center: CGPoint, radius: CGFloat) -> Path {
        switch settings.nodeShape {
        case .circle:
            return Path(ellipseIn: CGRect(
                x: center.x - radius, y: center.y - radius,
                width: radius * 2, height: radius * 2
            ))
        case .square:
            return Path(roundedRect: CGRect(
                x: center.x - radius, y: center.y - radius,
                width: radius * 2, height: radius * 2
            ), cornerRadius: radius * 0.32)
        case .wide:
            let halfWidth = radius * 1.7
            let halfHeight = radius * 0.72
            return Path(roundedRect: CGRect(
                x: center.x - halfWidth, y: center.y - halfHeight,
                width: halfWidth * 2, height: halfHeight * 2
            ), cornerRadius: halfHeight * 0.55)
        }
    }

    /// ラベルをノードの下端から離すためのオフセット(形によって高さが違う)
    func labelOffset(for radius: CGFloat) -> CGFloat {
        (settings.nodeShape == .wide ? radius * 0.72 : radius) + 13
    }

    /// 粘り気のある糸のようなエッジ(納豆の糸)。
    /// 親側が太く、中央がきゅっとくびれ、子側へ細く伸びる。輪郭は曲線で描く。
    func viscousEdgePath(from pa: CGPoint, to pb: CGPoint, parentWidth: CGFloat, childWidth: CGFloat) -> Path {
        let dx = pb.x - pa.x
        let dy = pb.y - pa.y
        let length = max(hypot(dx, dy), 0.001)
        let nx = -dy / length
        let ny = dx / length
        let mid = CGPoint(x: (pa.x + pb.x) / 2, y: (pa.y + pb.y) / 2)
        // 中央のくびれ幅。曲線の制御点に使うことで糸が引き伸ばされた質感になる
        let waist = min(parentWidth, childWidth) * 0.35

        let a1 = CGPoint(x: pa.x + nx * parentWidth / 2, y: pa.y + ny * parentWidth / 2)
        let b1 = CGPoint(x: pb.x + nx * childWidth / 2, y: pb.y + ny * childWidth / 2)
        let b2 = CGPoint(x: pb.x - nx * childWidth / 2, y: pb.y - ny * childWidth / 2)
        let a2 = CGPoint(x: pa.x - nx * parentWidth / 2, y: pa.y - ny * parentWidth / 2)
        let c1 = CGPoint(x: mid.x + nx * waist / 2, y: mid.y + ny * waist / 2)
        let c2 = CGPoint(x: mid.x - nx * waist / 2, y: mid.y - ny * waist / 2)

        var path = Path()
        path.move(to: a1)
        path.addQuadCurve(to: b1, control: c1)
        path.addLine(to: b2)
        path.addQuadCurve(to: a2, control: c2)
        path.closeSubpath()
        return path
    }

    // MARK: - レイヤー描画

    /// Obsidian 風のドットグリッド背景(ワールド座標に追従)
    private func drawDotGrid(in context: inout GraphicsContext, size: CGSize) {
        let worldSpacing: CGFloat = 30
        let step = worldSpacing * scale
        guard step > 6 else { return }

        let dotRadius: CGFloat = max(0.7, min(1.3, scale * 0.9))
        let opacity: Double = max(0, min(0.09, 0.04 + Double(scale - 0.3) * 0.06))

        let originX = pan.width * scale + size.width / 2
        let originY = pan.height * scale + size.height / 2

        var startX = originX.truncatingRemainder(dividingBy: step)
        if startX > 0 { startX -= step }
        var startY = originY.truncatingRemainder(dividingBy: step)
        if startY > 0 { startY -= step }

        var x = startX
        while x <= size.width + step {
            var y = startY
            while y <= size.height + step {
                context.fill(
                    Path(ellipseIn: CGRect(x: x - dotRadius, y: y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)),
                    with: .color(ink.opacity(opacity))
                )
                y += step
            }
            x += step
        }
    }

    /// エッジ(from = 親)。設定により親側が太い「粘りの糸」形状で描く
    private func drawEdges(in context: inout GraphicsContext, size: CGSize, positions: [UUID: CGPoint], dim: DimInfo) {
        for link in store.links {
            guard let a = positions[link.from], let b = positions[link.to] else { continue }
            let pa = worldToScreen(a, size: size)
            let pb = worldToScreen(b, size: size)

            let touchesSelection = selectedID != nil && (link.from == selectedID || link.to == selectedID)
            let alpha = min(dim.alpha(link.from), dim.alpha(link.to))
            let edgeColor: Color = touchesSelection
                ? Theme.accent.opacity(0.75)
                : ink.opacity(0.16 * alpha + 0.03)

            if settings.taperedEdges {
                let strand = viscousEdgePath(
                    from: pa, to: pb,
                    parentWidth: touchesSelection ? 5.0 : 4.0,
                    childWidth: touchesSelection ? 1.4 : 0.8
                )
                context.fill(strand, with: .color(edgeColor))
            } else {
                var path = Path()
                path.move(to: pa)
                path.addLine(to: pb)
                context.stroke(path, with: .color(edgeColor), lineWidth: touchesSelection ? 1.8 : 1.0)
            }

            if touchesSelection {
                drawFlowDot(in: &context, from: pa, to: pb)
            }
        }
    }

    /// 選択エッジを流れるドット(親→子の向き)
    private func drawFlowDot(in context: inout GraphicsContext, from pa: CGPoint, to pb: CGPoint) {
        let t = CGFloat(animPhase / (.pi * 2))
        let x = pa.x + (pb.x - pa.x) * t
        let y = pa.y + (pb.y - pa.y) * t
        var glow = context
        glow.addFilter(.blur(radius: 5))
        glow.fill(
            Path(ellipseIn: CGRect(x: x - 5, y: y - 5, width: 10, height: 10)),
            with: .color(Theme.accent.opacity(0.6))
        )
        context.fill(
            Path(ellipseIn: CGRect(x: x - 1.8, y: y - 1.8, width: 3.6, height: 3.6)),
            with: .color(ink.opacity(0.8))
        )
    }

    /// リンクモード中: 起点ノードから指先へのプレビューライン
    private func drawLinkingPreview(in context: inout GraphicsContext, size: CGSize, positions: [UUID: CGPoint]) {
        guard let fromID = linkingFrom, let fromPos = positions[fromID], let touch = linkingTouchLocation else { return }
        let pa = worldToScreen(fromPos, size: size)
        var line = Path()
        line.move(to: pa)
        line.addLine(to: touch)
        let dashPhase = CGFloat(animPhase * 8).truncatingRemainder(dividingBy: 11)
        context.stroke(
            line,
            with: .color(Theme.accent.opacity(0.85)),
            style: StrokeStyle(lineWidth: 1.8, dash: [6, 5], dashPhase: dashPhase)
        )
    }

    private func drawNodes(in context: inout GraphicsContext, size: CGSize, positions: [UUID: CGPoint], dim: DimInfo) {
        for node in store.nodes {
            guard let worldPos = positions[node.id] else { continue }
            let sp = worldToScreen(worldPos, size: size)
            let r = nodeRadius(node.id) * scale
            let color = Theme.nodeColor(node.colorIndex)
            let alpha = dim.alpha(node.id)

            if settings.nodeGlow {
                // 外側グロー(広く柔らかく — Obsidian 風)
                var outerGlow = context
                outerGlow.addFilter(.blur(radius: r * 1.1))
                outerGlow.fill(
                    nodePath(center: sp, radius: r * 1.55),
                    with: .color(color.opacity(0.28 * alpha))
                )
                // 内側グロー
                var innerGlow = context
                innerGlow.addFilter(.blur(radius: r * 0.35))
                innerGlow.fill(
                    nodePath(center: sp, radius: r * 1.08),
                    with: .color(color.opacity(0.55 * alpha))
                )
            }

            // 本体
            context.fill(nodePath(center: sp, radius: r), with: .color(color.opacity(alpha)))

            // 選択リング(sin 波でじわっとパルス)
            if node.id == selectedID {
                let pulse = CGFloat(sin(animPhase * 2) * 0.5 + 0.5)
                context.stroke(
                    nodePath(center: sp, radius: r + 3 + pulse * 3.5),
                    with: .color(ink.opacity(0.22 + pulse * 0.52)),
                    lineWidth: 1.5
                )
                context.stroke(
                    nodePath(center: sp, radius: r + 3),
                    with: .color(ink.opacity(0.9)),
                    lineWidth: 1.8
                )
            }

            // リンクモードの起点は破線リングで示す
            if node.id == linkingFrom {
                context.stroke(
                    nodePath(center: sp, radius: r + 8),
                    with: .color(Theme.accent),
                    style: StrokeStyle(lineWidth: 1.6, dash: [5, 4])
                )
            }

            // 検索ヒットのリング
            if dim.searchActive && dim.searchMatches.contains(node.id) {
                context.stroke(
                    nodePath(center: sp, radius: r + 5),
                    with: .color(Theme.accent.opacity(0.9)),
                    lineWidth: 1.5
                )
            }

            drawNodeLabel(in: &context, node: node, center: sp, radius: r, alpha: alpha)
        }
    }

    /// ノードのラベル。設定により「ノードの中」または「ノードの下」に描く
    private func drawNodeLabel(in context: inout GraphicsContext, node: FolderNode, center sp: CGPoint, radius r: CGFloat, alpha: CGFloat) {
        let title = node.title.isEmpty ? "無題" : node.title
        if settings.labelStyle == .inside {
            // ノードの中に描く(ノードが小さすぎるときは省略)
            guard r >= 12 else { return }
            let fontSize = min(13, max(8, r * 0.42))
            let resolved = context.resolve(
                Text(title)
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.labelOnNode(node.colorIndex).opacity(alpha))
            )
            // 形の内側に収まる矩形に流し込む(はみ出す分は折り返し・クリップ)
            let box: CGSize
            switch settings.nodeShape {
            case .circle: box = CGSize(width: r * 1.5, height: r * 1.5)
            case .square: box = CGSize(width: r * 1.8, height: r * 1.8)
            case .wide: box = CGSize(width: r * 3.1, height: r * 1.3)
            }
            let measured = resolved.measure(in: box)
            context.draw(
                resolved,
                in: CGRect(
                    x: sp.x - measured.width / 2,
                    y: sp.y - measured.height / 2,
                    width: measured.width,
                    height: measured.height
                )
            )
        } else if scale > 0.45 {
            // ノードの下に描く(ズームインで表示)
            let labelAlpha = min(1.0, (scale - 0.45) * 3.0) * alpha
            context.draw(
                Text(title)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(ink.opacity(0.75 * labelAlpha)),
                at: CGPoint(x: sp.x, y: sp.y + labelOffset(for: r))
            )
        }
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

        context.stroke(
            nodePath(center: pb, radius: nodeRadius(targetID) * scale + 8),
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
                with: .color(ink.opacity(0.9 * alpha)),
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
            context.fill(Path(ellipseIn: core), with: .color(ink.opacity(alpha)))
        }
    }
}
