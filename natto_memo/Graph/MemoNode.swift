import SpriteKit

final class MemoNode: SKNode {
    var memo: Memo {
        didSet { syncVisuals() }
    }

    static let minRadius: CGFloat = 30
    static let maxRadius: CGFloat = 160

    private let circle: SKShapeNode
    private let label: SKLabelNode

    init(memo: Memo) {
        self.memo = memo
        self.circle = SKShapeNode()
        self.label = SKLabelNode()
        super.init()
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        // Circle is invisible — the metaball layer in GraphScene renders the blob visuals
        circle.fillColor = .clear
        circle.strokeColor = .clear
        circle.lineWidth = 0
        addChild(circle)

        label.fontSize = 13
        label.fontColor = .white
        label.fontName = "Helvetica Neue"
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.numberOfLines = 3
        label.preferredMaxLayoutWidth = CGFloat(memo.radius) * 1.4
        addChild(label)

        syncVisuals()
        isUserInteractionEnabled = false
    }

    private func syncVisuals() {
        let r = CGFloat(memo.radius)
        circle.path = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), transform: nil)
        label.preferredMaxLayoutWidth = r * 1.4
        label.text = memo.content.isEmpty ? "＋" : String(memo.content.prefix(40))
    }

    func applyPinchScale(_ scale: CGFloat, startRadius: Double) {
        let next = CGFloat(startRadius) * scale
        memo.radius = Double(next.clamped(to: MemoNode.minRadius...MemoNode.maxRadius))
    }

    func hitTestCircle(_ point: CGPoint) -> Bool {
        let r = CGFloat(memo.radius)
        return hypot(point.x - position.x, point.y - position.y) <= r
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
