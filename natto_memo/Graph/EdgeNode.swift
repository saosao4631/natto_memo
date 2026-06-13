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

    func cutAnimation(completion: @escaping () -> Void) {
        let flash = SKAction.sequence([
            .colorize(with: .red, colorBlendFactor: 1, duration: 0.08),
            .fadeOut(withDuration: 0.15)
        ])
        run(flash) { completion() }
    }
}
