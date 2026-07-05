import XCTest
@testable import natto_memo

final class ForceLayoutEngineTests: XCTestCase {
    private let dt: CGFloat = 1.0 / 60.0

    private func makeEngine(positions: [UUID: CGPoint]) -> ForceLayoutEngine {
        let engine = ForceLayoutEngine()
        engine.syncBodies(ids: Array(positions.keys)) { positions[$0]! }
        return engine
    }

    func testSyncBodiesAddsAndRemoves() {
        let a = UUID(), b = UUID()
        let engine = ForceLayoutEngine()

        var changed = engine.syncBodies(ids: [a, b]) { _ in .zero }
        XCTAssertTrue(changed)
        XCTAssertEqual(engine.bodies.count, 2)

        changed = engine.syncBodies(ids: [a, b]) { _ in .zero }
        XCTAssertFalse(changed, "同じ集合なら変更なし")

        changed = engine.syncBodies(ids: [a]) { _ in .zero }
        XCTAssertTrue(changed)
        XCTAssertEqual(engine.bodies.count, 1)
        XCTAssertNil(engine.position(of: b))
    }

    func testRepulsionPushesUnlinkedNodesApart() {
        let a = UUID(), b = UUID()
        let engine = makeEngine(positions: [
            a: CGPoint(x: -5, y: 0),
            b: CGPoint(x: 5, y: 0),
        ])

        let initialDistance = distance(engine, a, b)
        for _ in 0..<120 { engine.step(edges: [], dt: dt) }

        XCTAssertGreaterThan(distance(engine, a, b), initialDistance,
                             "リンクなしの近接ノードは反発して離れる")
    }

    func testSpringPullsLinkedNodesTogether() {
        let a = UUID(), b = UUID()
        let engine = makeEngine(positions: [
            a: CGPoint(x: -250, y: 0),
            b: CGPoint(x: 250, y: 0),
        ])

        let initialDistance = distance(engine, a, b)
        for _ in 0..<600 { engine.step(edges: [(a, b)], dt: dt) }

        let finalDistance = distance(engine, a, b)
        XCTAssertLessThan(finalDistance, initialDistance,
                          "リンクされたノードはバネで引き寄せられる")
        XCTAssertGreaterThan(finalDistance, 20, "重なるほどは近づかない(反発とのつり合い)")
    }

    func testSimulationSettles() {
        let ids = (0..<6).map { _ in UUID() }
        var positions: [UUID: CGPoint] = [:]
        for (index, id) in ids.enumerated() {
            positions[id] = CGPoint(x: Double(index) * 37 - 90, y: Double(index % 3) * 53 - 50)
        }
        let engine = makeEngine(positions: positions)
        let edges = (1..<ids.count).map { (ids[0], ids[$0]) }

        for _ in 0..<3000 {
            engine.step(edges: edges, dt: dt)
            if engine.isSettled { break }
        }
        XCTAssertTrue(engine.isSettled, "減衰によりシミュレーションは静止する")
    }

    func testPinnedNodeDoesNotMove() {
        let a = UUID(), b = UUID()
        let engine = makeEngine(positions: [
            a: CGPoint(x: 0, y: 0),
            b: CGPoint(x: 30, y: 0),
        ])
        let pinPoint = CGPoint(x: 100, y: 100)
        engine.pin(a, at: pinPoint)

        for _ in 0..<200 { engine.step(edges: [(a, b)], dt: dt) }

        XCTAssertEqual(engine.position(of: a), pinPoint, "ピン留めしたノードは動かない")
        engine.unpin(a)
        XCTAssertFalse(engine.isSettled, "unpin で再度シミュレーションが動く")
    }

    func testReleaseThrowsNodeWithVelocity() {
        let a = UUID()
        let engine = makeEngine(positions: [a: .zero])
        engine.pin(a, at: .zero)

        engine.release(a, velocity: CGVector(dx: 300, dy: 0))
        engine.step(edges: [], dt: dt)

        let position = engine.position(of: a)!
        XCTAssertGreaterThan(position.x, 0, "フリックの初速で放った方向へ動く")
        XCTAssertFalse(engine.bodies[a]!.isPinned, "release でピンが外れる")
    }

    func testReleaseClampsVelocityToMaxSpeed() {
        let a = UUID()
        let engine = makeEngine(positions: [a: .zero])

        engine.release(a, velocity: CGVector(dx: 1_000_000, dy: 0))

        let v = engine.bodies[a]!.velocity
        let speed = sqrt(v.dx * v.dx + v.dy * v.dy)
        XCTAssertLessThanOrEqual(speed, engine.params.maxSpeed + 0.001, "初速は最大速度に制限される")
    }

    func testApplyImpulsePushesNearbyBodiesOnly() {
        let center = UUID(), near = UUID(), far = UUID()
        let engine = makeEngine(positions: [
            center: .zero,
            near: CGPoint(x: 50, y: 0),
            far: CGPoint(x: 500, y: 0),
        ])

        engine.applyImpulse(at: .zero, strength: 100, radius: 200, excluding: center)

        XCTAssertGreaterThan(engine.bodies[near]!.velocity.dx, 0, "半径内のノードは外向きに押される")
        XCTAssertEqual(engine.bodies[far]!.velocity.dx, 0, "半径外のノードには影響しない")
        XCTAssertEqual(engine.bodies[center]!.velocity.dx, 0, "excluding 指定のノードは押されない")
        XCTAssertFalse(engine.isSettled, "インパルスでシミュレーションが再開する")
    }

    func testEmptyEngineIsSettled() {
        let engine = ForceLayoutEngine()
        engine.step(edges: [], dt: dt)
        XCTAssertTrue(engine.isSettled)
    }

    private func distance(_ engine: ForceLayoutEngine, _ a: UUID, _ b: UUID) -> CGFloat {
        let pa = engine.position(of: a)!
        let pb = engine.position(of: b)!
        return hypot(pa.x - pb.x, pa.y - pb.y)
    }
}
