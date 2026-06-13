import XCTest
@testable import natto_memo

final class MemoGraphTests: XCTestCase {
    func testConnectCreateEdge() {
        let graph = MemoGraph()
        let m1 = Memo(content: "A")
        let m2 = Memo(content: "B")
        graph.addMemo(m1)
        graph.addMemo(m2)
        graph.connect(parent: m1.id, child: m2.id)
        XCTAssertEqual(graph.edges.count, 1)
    }

    func testDuplicateConnectIgnored() {
        let graph = MemoGraph()
        let m1 = Memo(content: "A")
        let m2 = Memo(content: "B")
        graph.addMemo(m1)
        graph.addMemo(m2)
        graph.connect(parent: m1.id, child: m2.id)
        graph.connect(parent: m1.id, child: m2.id)
        XCTAssertEqual(graph.edges.count, 1)
    }

    func testDisconnect() {
        let graph = MemoGraph()
        let m1 = Memo(content: "A")
        let m2 = Memo(content: "B")
        graph.addMemo(m1)
        graph.addMemo(m2)
        graph.connect(parent: m1.id, child: m2.id)
        let edgeID = graph.edges[0].id
        graph.disconnect(edgeID: edgeID)
        XCTAssertTrue(graph.edges.isEmpty)
    }
}
