import SpriteKit
import UIKit
import Combine
import CoreImage

// Chains GaussianBlur + high-contrast to produce metaball threshold outlines
private final class OutlineMetaballFilter: CIFilter {
    @objc var inputImage: CIImage?
    override var outputImage: CIImage? {
        guard let input = inputImage else { return nil }
        return input
            .applyingFilter("CIGaussianBlur",    parameters: ["inputRadius": 9.0])
            .applyingFilter("CIColorControls",   parameters: [
                "inputContrast":   28.0,
                "inputBrightness": -0.22,
                "inputSaturation": 0.0
            ])
    }
}

// MARK: - GraphScene

final class GraphScene: SKScene {
    private let store: MemoStore
    private var graph: MemoGraph { store.graph }

    private var memoNodes: [UUID: MemoNode] = [:]
    private var edgeNodes: [UUID: EdgeNode] = [:]
    private var cancellables: Set<AnyCancellable> = []

    // White blobs behind fill circles — merges into joint outline when circles touch
    private let outlineLayer: SKEffectNode = {
        let n = SKEffectNode()
        n.filter = OutlineMetaballFilter()
        n.shouldEnableEffects = true
        n.shouldRasterize = false
        n.zPosition = 0
        return n
    }()
    private var outlineBlobNodes: [UUID: SKShapeNode] = [:]

    // Drag state
    private var draggedNode: MemoNode?
    private var dragOffset: CGPoint = .zero

    // Pinch state
    private var pinchTouches: [UITouch] = []
    private var pinchStartDistance: CGFloat = 0
    private var pinchTargetNode: MemoNode?
    private var pinchStartRadius: Double = 0

    // Slice state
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
        addChild(outlineLayer)          // outline layer first (bottom)
        rebuildScene()
        graph.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuildScene() }
            .store(in: &cancellables)
    }

    private func rebuildScene() {
        syncOutlineBlobs()
        syncMemoNodes()
        syncEdgeNodes()
    }

    // MARK: Outline metaball layer

    private func syncOutlineBlobs() {
        let currentIDs = Set(graph.memos.map(\.id))
        for id in Set(outlineBlobNodes.keys).subtracting(currentIDs) {
            outlineBlobNodes[id]?.removeFromParent()
            outlineBlobNodes.removeValue(forKey: id)
        }
        for memo in graph.memos where outlineBlobNodes[memo.id] == nil {
            let blob = SKShapeNode()
            blob.fillColor = UIColor(white: 0.93, alpha: 1.0)
            blob.strokeColor = .clear
            outlineLayer.addChild(blob)
            outlineBlobNodes[memo.id] = blob
        }
    }

    // MARK: Memo & Edge nodes

    private func syncMemoNodes() {
        let currentIDs = Set(graph.memos.map(\.id))
        for id in Set(memoNodes.keys).subtracting(currentIDs) {
            memoNodes[id]?.removeFromParent()
            memoNodes.removeValue(forKey: id)
        }
        for memo in graph.memos {
            if let node = memoNodes[memo.id] {
                node.memo = memo
            } else {
                let node = MemoNode(memo: memo)
                node.position = CGPoint(x: memo.positionX, y: memo.positionY)
                node.zPosition = 1   // above outline layer
                addChild(node)
                memoNodes[memo.id] = node
            }
        }
    }

    private func syncEdgeNodes() {
        let currentIDs = Set(graph.edges.map(\.id))
        for id in Set(edgeNodes.keys).subtracting(currentIDs) {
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
        // Keep outline blobs in sync with live node positions/sizes
        for (id, memoNode) in memoNodes {
            guard let blob = outlineBlobNodes[id] else { continue }
            blob.position = memoNode.position
            let r = CGFloat(memoNode.memo.radius) + 6
            blob.path = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), transform: nil)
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

        sliceTrail.append(loc)
        if sliceTrail.count >= 3 { isSlicing = true }
        if isSlicing {
            updateSliceVisual()
            detectEdgeCuts()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let allTouches = event?.allTouches else { return }
        let remainingTouches = allTouches.filter { $0.phase != .ended && $0.phase != .cancelled }

        if remainingTouches.isEmpty { endPinch() }

        guard let touch = touches.first else { return }
        let loc = touch.location(in: self)

        if let dragged = draggedNode {
            finalizeDrag(node: dragged, at: loc)
            draggedNode = nil
        } else if !isSlicing, sliceTrail.count <= 2 {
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
        node.memo.positionX = Double(node.position.x)
        node.memo.positionY = Double(node.position.y)
        graph.updateMemo(node.memo)

        guard let target = memoNodeAt(loc), target !== node else {
            node.run(.sequence([
                .scale(to: 1.08, duration: 0.07),
                .scale(to: 0.96, duration: 0.08),
                .scale(to: 1.0,  duration: 0.05)
            ]))
            return
        }
        graph.connect(parent: target.memo.id, child: node.memo.id)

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
            ?? memoNodes.values.min(by: {
                hypot($0.position.x - mid.x, $0.position.y - mid.y) <
                hypot($1.position.x - mid.x, $1.position.y - mid.y)
            })
        pinchStartRadius = pinchTargetNode?.memo.radius ?? 0
        pinchTouches = Array(allTouches.prefix(2))
    }

    private func updatePinch(allTouches: [UITouch]) {
        guard allTouches.count >= 2, let node = pinchTargetNode else { return }
        let a = allTouches[0].location(in: self)
        let b = allTouches[1].location(in: self)
        let currentDistance = hypot(b.x - a.x, b.y - a.y)
        guard pinchStartDistance > 0 else { return }
        node.applyPinchScale(currentDistance / pinchStartDistance, startRadius: pinchStartRadius)
    }

    private func endPinch() {
        if let node = pinchTargetNode { graph.updateMemo(node.memo) }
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

    // MARK: Tap → open detail

    private func handleTap(at loc: CGPoint) {
        if let node = memoNodeAt(loc) {
            node.playTapAnimation()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) { [weak self] in
                self?.store.memoTapPublisher.send(node.memo)
            }
        } else {
            let memo = Memo(
                title: "",
                content: "",
                positionX: Double(loc.x),
                positionY: Double(loc.y),
                radius: 50
            )
            graph.addMemo(memo)
            syncMemoNodes()
            syncOutlineBlobs()
            if let node = memoNodes[memo.id] {
                node.playAppearAnimation()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
                    self?.store.memoTapPublisher.send(memo)
                }
            }
        }
    }

    // MARK: Helpers

    private func memoNodeAt(_ point: CGPoint) -> MemoNode? {
        memoNodes.values.first { $0.hitTestCircle(point) }
    }

    private func segmentsIntersect(_ a: CGPoint, _ b: CGPoint,
                                   _ c: CGPoint, _ d: CGPoint) -> Bool {
        let d1 = cross(c, d, a), d2 = cross(c, d, b)
        let d3 = cross(a, b, c), d4 = cross(a, b, d)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) &&
               ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }

    private func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
    }
}
