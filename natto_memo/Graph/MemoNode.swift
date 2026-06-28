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
        // Outline is handled by the outline metaball layer in GraphScene
        circle.fillColor = UIColor(red: 0.18, green: 0.42, blue: 0.95, alpha: 0.82)
        circle.strokeColor = .clear
        circle.lineWidth = 0
        addChild(circle)

        label.fontSize = 13
        label.fontColor = .white
        label.fontName = "Helvetica Neue Medium"
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.numberOfLines = 2
        label.preferredMaxLayoutWidth = CGFloat(memo.radius) * 1.4
        label.zPosition = 1
        addChild(label)

        syncVisuals()
        isUserInteractionEnabled = false
    }

    private func syncVisuals() {
        let r = CGFloat(memo.radius)
        circle.path = CGPath(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), transform: nil)
        label.preferredMaxLayoutWidth = r * 1.4
        label.text = displayTitle()
    }

    private func displayTitle() -> String {
        if !memo.title.isEmpty { return String(memo.title.prefix(18)) }
        if memo.content.isEmpty { return "＋" }
        let firstLine = memo.content.components(separatedBy: "\n").first ?? memo.content
        return String(firstLine.prefix(18))
    }

    func applyPinchScale(_ scale: CGFloat, startRadius: Double) {
        let next = CGFloat(startRadius) * scale
        memo.radius = Double(next.clamped(to: MemoNode.minRadius...MemoNode.maxRadius))
    }

    func hitTestCircle(_ point: CGPoint) -> Bool {
        let r = CGFloat(memo.radius)
        return hypot(point.x - position.x, point.y - position.y) <= r
    }

    // MARK: Animations

    func playAppearAnimation() {
        xScale = 0.05; yScale = 0.05
        let appear = SKAction.sequence([
            SKAction.scale(to: 1.18, duration: 0.13),
            SKAction.scale(to: 0.92, duration: 0.10),
            SKAction.scale(to: 1.05, duration: 0.08),
            SKAction.scale(to: 1.0,  duration: 0.05)
        ])
        run(appear)
    }

    func playTapAnimation() {
        removeAction(forKey: "tap")
        xScale = 1; yScale = 1
        let bounce = SKAction.sequence([
            SKAction.scale(to: 1.22, duration: 0.08),
            SKAction.scale(to: 0.90, duration: 0.10),
            SKAction.scale(to: 1.07, duration: 0.09),
            SKAction.scale(to: 0.97, duration: 0.07),
            SKAction.scale(to: 1.0,  duration: 0.05)
        ])
        run(bounce, withKey: "tap")
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
