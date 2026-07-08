import SwiftUI

/// GraphCanvasView のジェスチャと当たり判定。
/// 状態機械(dragState)の分岐は DESIGN.md §7 を参照。
extension GraphCanvasView {

    // MARK: - 当たり判定

    func hitTest(screenPoint: CGPoint, size: CGSize) -> UUID? {
        var best: (id: UUID, distance: CGFloat)?
        for (id, worldPos) in engine.currentPositions {
            let sp = worldToScreen(worldPos, size: size)
            let dx = sp.x - screenPoint.x
            let dy = sp.y - screenPoint.y
            let distance = sqrt(dx * dx + dy * dy)
            // 横長ノードは当たり判定も広めに取る
            let shapeFactor: CGFloat = settings.nodeShape == .wide ? 1.7 : 1.0
            let hitRange = nodeRadius(id) * shapeFactor * scale + 16
            if distance <= hitRange && (best == nil || distance < best!.distance) {
                best = (id, distance)
            }
        }
        return best?.id
    }

    /// 線(エッジ)の近くから始まったドラッグか(スワイプ切断の開始判定)
    func edgeHit(screenPoint: CGPoint, size: CGSize) -> Bool {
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
    func cutEdges(from a: CGPoint, to b: CGPoint, size: CGSize) {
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
    func snapTarget(for draggedID: UUID, size: CGSize) -> UUID? {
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

    func dragGesture(size: CGSize) -> some Gesture {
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

    var zoomGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let base = gestureStartScale ?? scale
                gestureStartScale = base
                scale = min(max(base * value, 0.25), 3.0)
            }
            .onEnded { _ in gestureStartScale = nil }
    }

    func tapGesture(size: CGSize) -> some Gesture {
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

    func doubleTapGesture(size: CGSize) -> some Gesture {
        SpatialTapGesture(count: 2)
            .onEnded { value in
                if let id = hitTest(screenPoint: value.location, size: size) {
                    detailID = id
                } else {
                    let world = screenToWorld(value.location, size: size)
                    let node = store.addNode(title: "", at: world, parent: selectedID)
                    selectedID = node.id
                    // 生まれた場所の周囲を少し押しのける(ポップ演出)
                    engine.applyImpulse(at: world, strength: 90, radius: 150, excluding: node.id)
                    Haptics.medium()
                    engine.wake()
                }
            }
    }
}
