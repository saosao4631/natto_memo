import CoreGraphics

/// スワイプ切断などで使う幾何計算。UI 非依存で単体テスト可能。
enum GraphGeometry {
    /// 線分 p1-p2 と p3-p4 が交差するか(端点接触・共線は交差扱いしない)
    static func segmentsIntersect(_ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ p4: CGPoint) -> Bool {
        func cross(_ o: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        let d1 = cross(p3, p4, p1)
        let d2 = cross(p3, p4, p2)
        let d3 = cross(p1, p2, p3)
        let d4 = cross(p1, p2, p4)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0))
            && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }

    /// 線分同士の最短距離(交差していれば 0)。
    /// スワイプ切断は「線の上」から始まり軌跡が線をまたがないことがあるため、
    /// 交差判定だけでなく近接判定にもこれを使う。
    static func distanceBetweenSegments(_ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ p4: CGPoint) -> CGFloat {
        if segmentsIntersect(p1, p2, p3, p4) { return 0 }
        return min(
            min(distance(from: p1, toSegment: p3, p4), distance(from: p2, toSegment: p3, p4)),
            min(distance(from: p3, toSegment: p1, p2), distance(from: p4, toSegment: p1, p2))
        )
    }

    /// 点 p から線分 a-b への最短距離
    static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let abx = b.x - a.x
        let aby = b.y - a.y
        let length2 = abx * abx + aby * aby
        guard length2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * abx + (p.y - a.y) * aby) / length2))
        let projection = CGPoint(x: a.x + t * abx, y: a.y + t * aby)
        return hypot(p.x - projection.x, p.y - projection.y)
    }
}
