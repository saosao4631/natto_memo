import SpriteKit

final class EdgeNode: SKShapeNode {
    let edge: MemoEdge
    weak var fromNode: MemoNode?
    weak var toNode: MemoNode?

    init(edge: MemoEdge, from: MemoNode, to: MemoNode) {
        self.edge = edge
        self.fromNode = from
        self.toNode = to
        super.init()
        strokeColor = UIColor.systemBlue.withAlphaComponent(0.55)
        lineWidth = 1.5
        lineCap = .round
        zPosition = -1
        isUserInteractionEnabled = false
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refresh() {
        guard let a = fromNode?.position, let b = toNode?.position else { return }
        let path = CGMutablePath()
        path.move(to: a)

        // Slight curve for visual appeal
        let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        let offset = CGPoint(x: -(b.y - a.y) * 0.1, y: (b.x - a.x) * 0.1)
        let control = CGPoint(x: mid.x + offset.x, y: mid.y + offset.y)
        path.addQuadCurve(to: b, control: control)
        self.path = path
    }

    // Returns midpoint of edge for cut detection
    var midPoint: CGPoint {
        guard let a = fromNode?.position, let b = toNode?.position else { return .zero }
        return CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    func cutAnimation(at cutPoint: CGPoint, completion: @escaping () -> Void) {
        guard let from = fromNode, let to = toNode, let scene = parent else {
            removeFromParent(); completion(); return
        }

        let posA = from.position
        let posB = to.position
        let boundA = circleEdge(center: posA, radius: CGFloat(from.memo.radius), toward: cutPoint)
        let boundB = circleEdge(center: posB, radius: CGFloat(to.memo.radius), toward: cutPoint)

        let col = strokeColor
        let w = lineWidth

        let stringA = makeString(color: col, width: w)
        let stringB = makeString(color: col, width: w)
        scene.addChild(stringA)
        scene.addChild(stringB)

        removeFromParent()

        let dur: TimeInterval = 0.42

        func animate(node: SKShapeNode, anchor: CGPoint, tail: CGPoint) {
            let retract = SKAction.customAction(withDuration: dur * 0.82) { n, elapsed in
                let t = min(elapsed / dur, 1)
                let p = Self.snapEase(t)
                let ex = tail.x + (anchor.x - tail.x) * p
                let ey = tail.y + (anchor.y - tail.y) * p
                let path = CGMutablePath()
                path.move(to: anchor)
                path.addLine(to: CGPoint(x: ex, y: ey))
                (n as! SKShapeNode).path = path
            }
            let fade = SKAction.fadeOut(withDuration: dur * 0.18)
            node.run(.sequence([retract, fade])) { node.removeFromParent() }
        }

        animate(node: stringA, anchor: boundA, tail: cutPoint)
        animate(node: stringB, anchor: boundB, tail: cutPoint)

        completion()
    }

    private func makeString(color: UIColor, width: CGFloat) -> SKShapeNode {
        let n = SKShapeNode()
        n.strokeColor = color
        n.lineWidth = width
        n.lineCap = .round
        n.zPosition = zPosition
        return n
    }

    private func circleEdge(center: CGPoint, radius: CGFloat, toward point: CGPoint) -> CGPoint {
        let dx = point.x - center.x
        let dy = point.y - center.y
        let dist = max(hypot(dx, dy), 1)
        return CGPoint(x: center.x + dx / dist * radius,
                       y: center.y + dy / dist * radius)
    }

    // Fast snap with a small natto-like oscillation
    private static func snapEase(_ t: CGFloat) -> CGFloat {
        1 - exp(-6 * t) * cos(9 * t)
    }
}
