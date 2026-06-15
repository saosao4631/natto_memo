import SpriteKit
import UIKit
import Combine
import CoreImage


// MARK: - GraphScene

final class GraphScene: SKScene {
    private let store: MemoStore
    private var graph: MemoGraph { store.graph }

    private var memoNodes: [UUID: MemoNode] = [:]
    private var edgeNodes: [UUID: EdgeNode] = [:]
    private var cancellables: Set<AnyCancellable> = []

    // Single blur layer for blob rendering (avoiding nested SKEffectNode instability)
    private let blobLayer: SKEffectNode = {
        let n = SKEffectNode()
        n.filter = CIFilter(name: "CIGaussianBlur", parameters: ["inputRadius": 16.0])
        n.shouldEnableEffects = true
        n.shouldRasterize = false
        n.zPosition = -5
        return n
    }()
    private var blobNodes: [UUID: SKShapeNode] = [:]

    // Drag state
    private var draggedNode: MemoNode?
    private var dragOffset: CGPoint = .zero

    // Pinch state
    private var pinchTouches: [UITouch] = []
    private var pinchStartDistance: CGFloat = 0
    private var pinchTargetNode: MemoNode?
    private var pinchStartRadius: Double = 0

    // Slice state (1-finger fast swipe over empty space)
    private var sliceTrail: [CGPoint] = []
    private var sliceLine: SKShapeNode?
    private var isSlicing = false

    // MARK: Init

    init(store: MemoStore) {
        self.store = store
        super.init(size: .zero)
        backgroundColor = UIColor(white: 0.06, alpha: 1)
        scaleMode = .resizeFill
    }

    required init?(coder: NSCoder) { fatalError() }

    override func didMove(to view: SKView) {
        addChild(blobLayer)
        rebuildScene()
        graph.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildScene() }
            .store(in: &cancellables)
    }

    private func rebuildScene() {
        syncBlobNodes()
        syncMemoNodes()
        syncEdgeNodes()
    }

    private func syncBlobNodes() {
        let currentIDs = Set(graph.memos.map(\.id))
        for id in Set(blobNodes.keys).subtracting(currentIDs) {
            blobNodes[id]?.removeFromParent()
            blobNodes.removeValue(forKey: id)
        }
        for memo in graph.memos where blobNodes[memo.id] == nil {
            let blob = SKShapeNode()
            blob.fillColor = UIColor.systemBlue.withAlphaComponent(0.72)
            blob.strokeColor = .clear
            blob.lineWidth = 0
            blobLayer.addChild(blob)
            blobNodes[memo.id] = blob
        }
    }

    private func syncMemoNodes() {
        let currentIDs = Set(graph.memos.map(\.id))
        let renderedIDs = Set(memoNodes.keys)

        // Remove deleted
        for id in renderedIDs.subtracting(currentIDs) {
            memoNodes[id]?.removeFromParent()
            memoNodes.removeValue(forKey: id)
        }

        // Add new / update existing
        for memo in graph.memos {
            if let node = memoNodes[memo.id] {
                node.memo = memo  // refresh radius & text; position managed by drag/repulsion
            } else {
                let node = MemoNode(memo: memo)
                node.position = CGPoint(x: memo.positionX, y: memo.positionY)
                addChild(node)
                memoNodes[memo.id] = node
            }
        }
    }

    private func syncEdgeNodes() {
        let currentIDs = Set(graph.edges.map(\.id))
        let renderedIDs = Set(edgeNodes.keys)

        for id in renderedIDs.subtracting(currentIDs) {
            edgeNodes[id]?.removeFromParent()
            edgeNodes.removeValue(forKey: id)
        }

        for edge in graph.edges {
            guard edgeNodes[edge.id] == nil,
                  let fromNode = memoNodes[edge.parentID],
                  let toNode = memoNodes[edge.childID]
            else { continue }
            let edgeNode = EdgeNode(edge: edge, from: fromNode, to: toNode)
            addChild(edgeNode)
            edgeNodes[edge.id] = edgeNode
        }
    }

    override func update(_ currentTime: TimeInterval) {
        edgeNodes.values.forEach { $0.refresh() }
        applyRepulsion()
        // Keep blob layer in sync with live node positions/sizes
        for (id, memoNode) in memoNodes {
            guard let blob = blobNodes[id] else { continue }
            blob.position = memoNode.position
            let r = CGFloat(memoNode.memo.radius) + 8  // +8 compensates threshold shrinkage
            blob.path = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), transform: nil)
        }
    }

    private func applyRepulsion() {
        let nodes = Array(memoNodes.values)
        guard nodes.count > 1 else { return }

        for i in 0..<nodes.count {
            for j in (i+1)..<nodes.count {
                let a = nodes[i]
                let b = nodes[j]

                // 接続済みペアはスキップ
                guard !graph.edges.contains(where: {
                    ($0.parentID == a.memo.id && $0.childID == b.memo.id) ||
                    ($0.parentID == b.memo.id && $0.childID == a.memo.id)
                }) else { continue }

                let dx = b.position.x - a.position.x
                let dy = b.position.y - a.position.y
                let dist = max(hypot(dx, dy), 1)
                let minSep = CGFloat(a.memo.radius + b.memo.radius) + 24

                guard dist < minSep else { continue }

                let push = (minSep - dist) * 0.05
                let nx = dx / dist
                let ny = dy / dist

                if a !== draggedNode {
                    a.position.x -= nx * push
                    a.position.y -= ny * push
                }
                if b !== draggedNode {
                    b.position.x += nx * push
                    b.position.y += ny * push
                }
            }
        }
    }

    // MARK: Touch Handling

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let allTouches = event?.allTouches else { return }
        let activeTouches = allTouches.filter { $0.phase != .ended && $0.phase != .cancelled }

        if activeTouches.count >= 2 {
            beginPinch(allTouches: Array(activeTouches))
            return
        }

        guard let touch = touches.first else { return }
        let loc = touch.location(in: self)

        if let node = memoNodeAt(loc) {
            draggedNode = node
            dragOffset = CGPoint(x: node.position.x - loc.x, y: node.position.y - loc.y)
        } else {
            // Will determine slice vs canvas-pan on move
            sliceTrail = [loc]
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let allTouches = event?.allTouches else { return }
        let activeTouches = allTouches.filter { $0.phase != .ended && $0.phase != .cancelled }

        if activeTouches.count >= 2 {
            updatePinch(allTouches: Array(activeTouches))
            return
        }

        guard let touch = touches.first else { return }
        let loc = touch.location(in: self)

        if let node = draggedNode {
            node.position = CGPoint(x: loc.x + dragOffset.x, y: loc.y + dragOffset.y)
            return
        }

        // Slice mode: accumulate trail
        sliceTrail.append(loc)
        if sliceTrail.count >= 3 {
            isSlicing = true
        }
        if isSlicing {
            updateSliceVisual()
            detectEdgeCuts()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let allTouches = event?.allTouches else { return }
        let remainingTouches = allTouches.filter { $0.phase != .ended && $0.phase != .cancelled }

        if remainingTouches.isEmpty {
            endPinch()
        }

        guard let touch = touches.first else { return }
        let loc = touch.location(in: self)

        if let dragged = draggedNode {
            finalizeDrag(node: dragged, at: loc)
            draggedNode = nil
        } else if !isSlicing, sliceTrail.count <= 2 {
            // Short tap → create/edit
            handleTap(at: loc)
        }

        endSlice()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        draggedNode = nil
        endPinch()
        endSlice()
    }

    // MARK: Drag & Connect

    private func finalizeDrag(node: MemoNode, at loc: CGPoint) {
        // Persist position
        node.memo.positionX = Double(node.position.x)
        node.memo.positionY = Double(node.position.y)
        graph.updateMemo(node.memo)

        // Check drop target
        guard let target = memoNodeAt(loc), target !== node else { return }
        graph.connect(parent: target.memo.id, child: node.memo.id)

        // Snap child to edge of parent
        let dx = node.position.x - target.position.x
        let dy = node.position.y - target.position.y
        let dist = hypot(dx, dy)
        guard dist > 0 else { return }
        let snapRadius = CGFloat(target.memo.radius + node.memo.radius * 0.45)
        let snapPos = CGPoint(
            x: target.position.x + dx / dist * snapRadius,
            y: target.position.y + dy / dist * snapRadius
        )
        node.run(.move(to: snapPos, duration: 0.18))
        node.memo.positionX = Double(snapPos.x)
        node.memo.positionY = Double(snapPos.y)
        graph.updateMemo(node.memo)
        syncEdgeNodes()
    }

    // MARK: Pinch

    private func beginPinch(allTouches: [UITouch]) {
        guard allTouches.count >= 2 else { return }
        let a = allTouches[0].location(in: self)
        let b = allTouches[1].location(in: self)
        pinchStartDistance = hypot(b.x - a.x, b.y - a.y)
        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        pinchTargetNode = memoNodeAt(mid)
            ?? memoNodes.values.min(by: { hypot($0.position.x - mid.x, $0.position.y - mid.y) < hypot($1.position.x - mid.x, $1.position.y - mid.y) })
        pinchStartRadius = pinchTargetNode?.memo.radius ?? 0
        pinchTouches = Array(allTouches.prefix(2))
    }

    private func updatePinch(allTouches: [UITouch]) {
        guard allTouches.count >= 2, let node = pinchTargetNode else { return }
        let a = allTouches[0].location(in: self)
        let b = allTouches[1].location(in: self)
        let currentDistance = hypot(b.x - a.x, b.y - a.y)
        guard pinchStartDistance > 0 else { return }
        let scale = currentDistance / pinchStartDistance
        node.applyPinchScale(scale, startRadius: pinchStartRadius)
    }

    private func endPinch() {
        if let node = pinchTargetNode {
            graph.updateMemo(node.memo)
        }
        pinchTargetNode = nil
        pinchTouches = []
    }

    // MARK: Slice

    private func updateSliceVisual() {
        sliceLine?.removeFromParent()
        guard sliceTrail.count >= 2 else { return }
        let path = CGMutablePath()
        path.move(to: sliceTrail[0])
        for pt in sliceTrail.dropFirst() { path.addLine(to: pt) }
        let line = SKShapeNode(path: path)
        line.strokeColor = UIColor.systemRed.withAlphaComponent(0.7)
        line.lineWidth = 2
        line.lineCap = .round
        line.zPosition = 20
        addChild(line)
        sliceLine = line
    }

    private func detectEdgeCuts() {
        guard sliceTrail.count >= 2 else { return }
        let last = sliceTrail[sliceTrail.count - 1]
        let prev = sliceTrail[sliceTrail.count - 2]

        // Collect first — calling completion() synchronously would mutate edgeNodes
        // while iterating it, causing a Swift precondition crash.
        var cuts: [(EdgeNode, CGPoint)] = []
        for (_, edgeNode) in edgeNodes {
            guard let a = edgeNode.fromNode?.position,
                  let b = edgeNode.toNode?.position else { continue }
            if segmentsIntersect(prev, last, a, b) {
                cuts.append((edgeNode, segmentIntersectionPoint(prev, last, a, b)))
            }
        }

        for (edgeNode, cutPoint) in cuts {
            let edgeID = edgeNode.edge.id
            edgeNode.cutAnimation(at: cutPoint) {
                self.graph.disconnect(edgeID: edgeID)
                self.edgeNodes.removeValue(forKey: edgeID)
            }
        }
    }

    private func segmentIntersectionPoint(_ a: CGPoint, _ b: CGPoint,
                                           _ c: CGPoint, _ d: CGPoint) -> CGPoint {
        let denom = (d.y - c.y) * (b.x - a.x) - (d.x - c.x) * (b.y - a.y)
        guard abs(denom) > 0.001 else {
            return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        }
        let t = ((d.x - c.x) * (a.y - c.y) - (d.y - c.y) * (a.x - c.x)) / denom
        return CGPoint(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y))
    }

    private func endSlice() {
        sliceLine?.run(.fadeOut(withDuration: 0.15)) { [weak self] in
            self?.sliceLine?.removeFromParent()
            self?.sliceLine = nil
        }
        sliceTrail = []
        isSlicing = false
    }

    // MARK: Tap → Edit

    private func handleTap(at loc: CGPoint) {
        if let node = memoNodeAt(loc) {
            presentEditor(for: node.memo)
        } else {
            let memo = Memo(
                content: "",
                positionX: Double(loc.x),
                positionY: Double(loc.y),
                radius: 50
            )
            graph.addMemo(memo)
            syncMemoNodes()
            if let node = memoNodes[memo.id] {
                node.run(.sequence([
                    .scale(to: 0.1, duration: 0),
                    .scale(to: 1.05, duration: 0.15),
                    .scale(to: 1.0, duration: 0.08)
                ]))
                presentEditor(for: node.memo)
            }
        }
    }

    // MARK: Memo Editor

    private func presentEditor(for memo: Memo) {
        guard let vc = view?.window?.rootViewController else { return }
        let alert = UIAlertController(title: "メモ", message: nil, preferredStyle: .alert)
        alert.addTextField {
            $0.text = memo.content
            $0.placeholder = "メモを入力..."
            $0.returnKeyType = .done
        }
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self] _ in
            var updated = memo
            updated.content = alert.textFields?.first?.text ?? ""
            self?.graph.updateMemo(updated)
            self?.memoNodes[memo.id]?.memo = updated
        })
        alert.addAction(UIAlertAction(title: "削除", style: .destructive) { [weak self] _ in
            self?.deleteMemo(id: memo.id)
        })
        alert.addAction(UIAlertAction(title: "キャンセル", style: .cancel))
        vc.present(alert, animated: true)
    }

    private func deleteMemo(id: UUID) {
        graph.memos.removeAll { $0.id == id }
        graph.edges.removeAll { $0.parentID == id || $0.childID == id }
        memoNodes[id]?.removeFromParent()
        memoNodes.removeValue(forKey: id)
        syncEdgeNodes()
    }

    // MARK: Helpers

    private func memoNodeAt(_ point: CGPoint) -> MemoNode? {
        memoNodes.values.first { $0.hitTestCircle(point) }
    }

    private func segmentsIntersect(_ a: CGPoint, _ b: CGPoint,
                                   _ c: CGPoint, _ d: CGPoint) -> Bool {
        let d1 = cross(c, d, a)
        let d2 = cross(c, d, b)
        let d3 = cross(a, b, c)
        let d4 = cross(a, b, d)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) &&
               ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }

    private func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
    }
}

