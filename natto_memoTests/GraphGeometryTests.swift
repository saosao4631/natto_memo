import XCTest
@testable import natto_memo

final class GraphGeometryTests: XCTestCase {
    // MARK: - 線分交差(スワイプ切断の判定)

    func testCrossingSegmentsIntersect() {
        XCTAssertTrue(GraphGeometry.segmentsIntersect(
            CGPoint(x: -10, y: 0), CGPoint(x: 10, y: 0),
            CGPoint(x: 0, y: -10), CGPoint(x: 0, y: 10)
        ), "十字に交わる線分は交差")
    }

    func testSeparatedSegmentsDoNotIntersect() {
        XCTAssertFalse(GraphGeometry.segmentsIntersect(
            CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0),
            CGPoint(x: 0, y: 5), CGPoint(x: 10, y: 5)
        ), "平行な線分は交差しない")
        XCTAssertFalse(GraphGeometry.segmentsIntersect(
            CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0),
            CGPoint(x: 20, y: -5), CGPoint(x: 20, y: 5)
        ), "届いていない線分は交差しない")
    }

    func testDiagonalCross() {
        XCTAssertTrue(GraphGeometry.segmentsIntersect(
            CGPoint(x: -5, y: -5), CGPoint(x: 5, y: 5),
            CGPoint(x: -5, y: 5), CGPoint(x: 5, y: -5)
        ), "斜めの交差も検出する")
    }

    // MARK: - 線分同士の距離(スワイプ切断の近接判定)

    func testDistanceBetweenIntersectingSegmentsIsZero() {
        let d = GraphGeometry.distanceBetweenSegments(
            CGPoint(x: -10, y: 0), CGPoint(x: 10, y: 0),
            CGPoint(x: 0, y: -10), CGPoint(x: 0, y: 10)
        )
        XCTAssertEqual(d, 0, "交差していれば距離ゼロ")
    }

    func testDistanceBetweenSegmentAlongEdge() {
        // 線の上から線に沿ってなぞるケース(切断はこれで成立する必要がある)
        let d = GraphGeometry.distanceBetweenSegments(
            CGPoint(x: 1, y: 2), CGPoint(x: 8, y: 2),
            CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)
        )
        XCTAssertEqual(d, 2, accuracy: 0.001, "沿っている線分は垂直距離が返る")
    }

    func testDistanceBetweenFarSegments() {
        let d = GraphGeometry.distanceBetweenSegments(
            CGPoint(x: 0, y: 100), CGPoint(x: 10, y: 100),
            CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)
        )
        XCTAssertEqual(d, 100, accuracy: 0.001)
    }

    // MARK: - 点と線分の距離(切断開始の判定)

    func testDistanceToSegmentMiddle() {
        let d = GraphGeometry.distance(
            from: CGPoint(x: 5, y: 3),
            toSegment: CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)
        )
        XCTAssertEqual(d, 3, accuracy: 0.001, "線分の真上は垂直距離")
    }

    func testDistanceBeyondEndpointUsesEndpoint() {
        let d = GraphGeometry.distance(
            from: CGPoint(x: 14, y: 3),
            toSegment: CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)
        )
        XCTAssertEqual(d, 5, accuracy: 0.001, "端点の外側は端点までの距離")
    }

    func testDistanceToZeroLengthSegment() {
        let d = GraphGeometry.distance(
            from: CGPoint(x: 3, y: 4),
            toSegment: .zero, .zero
        )
        XCTAssertEqual(d, 5, accuracy: 0.001, "長さゼロの線分でも安全に距離を返す")
    }
}
