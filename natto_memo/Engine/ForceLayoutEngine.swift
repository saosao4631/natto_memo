import Foundation
import CoreGraphics

/// 力学レイアウトの1ボディ
struct LayoutBody {
    var position: CGPoint
    var velocity: CGVector = .zero
    var isPinned: Bool = false
}

/// Obsidian のグラフビュー風の力学レイアウトエンジン。
/// - ノード同士は反発(クーロン力)
/// - リンクで結ばれたノードはバネで引き合う
/// - 全体は原点へ弱い重力で引かれる
/// UI に依存しない純粋な計算クラスなので単体テスト可能。
final class ForceLayoutEngine {
    struct Parameters {
        var repulsion: CGFloat = 16000
        var maxRepulsion: CGFloat = 1600
        var springStiffness: CGFloat = 2.6
        var springRestLength: CGFloat = 110
        var centerPull: CGFloat = 0.5
        var damping: CGFloat = 0.82
        var maxSpeed: CGFloat = 700
        /// 平均速度がこれを下回ったら「静止」とみなす
        var settleThreshold: CGFloat = 3
    }

    var params = Parameters()
    private(set) var bodies: [UUID: LayoutBody] = [:]
    private(set) var isSettled = false

    // MARK: - ボディ管理

    /// ストア側のノード集合とボディを同期する。増減があれば true。
    @discardableResult
    func syncBodies(ids: [UUID], initialPosition: (UUID) -> CGPoint) -> Bool {
        var changed = false
        var next: [UUID: LayoutBody] = [:]
        next.reserveCapacity(ids.count)
        for id in ids {
            if let existing = bodies[id] {
                next[id] = existing
            } else {
                next[id] = LayoutBody(position: initialPosition(id))
                changed = true
            }
        }
        if next.count != bodies.count { changed = true }
        bodies = next
        if changed { wake() }
        return changed
    }

    func position(of id: UUID) -> CGPoint? { bodies[id]?.position }

    var currentPositions: [UUID: CGPoint] {
        bodies.mapValues(\.position)
    }

    /// ドラッグ中のノードを指座標へ固定する
    func pin(_ id: UUID, at point: CGPoint) {
        guard bodies[id] != nil else { return }
        bodies[id]?.position = point
        bodies[id]?.velocity = .zero
        bodies[id]?.isPinned = true
        wake()
    }

    func unpin(_ id: UUID) {
        bodies[id]?.isPinned = false
        wake()
    }

    /// ドラッグ終了時に初速を与えて放す(フリックで投げる)
    func release(_ id: UUID, velocity: CGVector) {
        guard bodies[id] != nil else { return }
        var v = velocity
        let speed = sqrt(v.dx * v.dx + v.dy * v.dy)
        if speed > params.maxSpeed {
            let ratio = params.maxSpeed / speed
            v.dx *= ratio
            v.dy *= ratio
        }
        bodies[id]?.isPinned = false
        bodies[id]?.velocity = v
        wake()
    }

    /// 指定点から放射状のインパルスを与える(タップの波紋演出)。
    /// 距離に応じて減衰し、radius の外には影響しない。
    func applyImpulse(at center: CGPoint, strength: CGFloat, radius: CGFloat, excluding: UUID? = nil) {
        for (id, var body) in bodies {
            guard id != excluding, !body.isPinned else { continue }
            var dx = body.position.x - center.x
            var dy = body.position.y - center.y
            var d = sqrt(dx * dx + dy * dy)
            guard d < radius else { continue }
            if d < 0.01 {
                dx = CGFloat.random(in: -1...1)
                dy = CGFloat.random(in: -1...1)
                d = max(sqrt(dx * dx + dy * dy), 0.01)
            }
            let falloff = 1 - d / radius
            body.velocity.dx += dx / d * strength * falloff
            body.velocity.dy += dy / d * strength * falloff
            bodies[id] = body
        }
        wake()
    }

    func wake() { isSettled = false }

    // MARK: - シミュレーション

    func step(edges: [(UUID, UUID)], dt: CGFloat) {
        guard !bodies.isEmpty else {
            isSettled = true
            return
        }

        let ids = Array(bodies.keys)
        var forces = [UUID: CGVector](minimumCapacity: ids.count)

        // 反発力(全ペア)
        for i in 0..<ids.count {
            let pa = bodies[ids[i]]!.position
            for j in (i + 1)..<ids.count {
                let pb = bodies[ids[j]]!.position
                var dx = pa.x - pb.x
                var dy = pa.y - pb.y
                var d2 = dx * dx + dy * dy
                if d2 < 0.01 {
                    // 完全に重なったら僅かにずらす
                    dx = CGFloat.random(in: -1...1)
                    dy = CGFloat.random(in: -1...1)
                    d2 = dx * dx + dy * dy
                }
                let d = sqrt(d2)
                let f = min(params.repulsion / d2, params.maxRepulsion)
                let fx = dx / d * f
                let fy = dy / d * f
                forces[ids[i], default: .zero] += CGVector(dx: fx, dy: fy)
                forces[ids[j], default: .zero] += CGVector(dx: -fx, dy: -fy)
            }
        }

        // バネ(リンク)
        for (from, to) in edges {
            guard let pa = bodies[from]?.position, let pb = bodies[to]?.position else { continue }
            let dx = pb.x - pa.x
            let dy = pb.y - pa.y
            let d = max(sqrt(dx * dx + dy * dy), 0.1)
            let f = params.springStiffness * (d - params.springRestLength)
            let fx = dx / d * f
            let fy = dy / d * f
            forces[from, default: .zero] += CGVector(dx: fx, dy: fy)
            forces[to, default: .zero] += CGVector(dx: -fx, dy: -fy)
        }

        // 中心への重力 + 積分
        var totalSpeed: CGFloat = 0
        var movableCount = 0
        for id in ids {
            var body = bodies[id]!
            guard !body.isPinned else { continue }
            movableCount += 1

            var f = forces[id] ?? .zero
            f.dx -= body.position.x * params.centerPull
            f.dy -= body.position.y * params.centerPull

            body.velocity.dx = (body.velocity.dx + f.dx * dt) * params.damping
            body.velocity.dy = (body.velocity.dy + f.dy * dt) * params.damping

            var speed = sqrt(body.velocity.dx * body.velocity.dx + body.velocity.dy * body.velocity.dy)
            if speed > params.maxSpeed {
                let ratio = params.maxSpeed / speed
                body.velocity.dx *= ratio
                body.velocity.dy *= ratio
                speed = params.maxSpeed
            }

            body.position.x += body.velocity.dx * dt
            body.position.y += body.velocity.dy * dt
            totalSpeed += speed
            bodies[id] = body
        }

        if movableCount == 0 {
            isSettled = true
        } else {
            isSettled = (totalSpeed / CGFloat(movableCount)) < params.settleThreshold
        }
    }
}

private extension CGVector {
    static func += (lhs: inout CGVector, rhs: CGVector) {
        lhs.dx += rhs.dx
        lhs.dy += rhs.dy
    }
}
