import XCTest
@testable import natto_memo

final class ModelTests: XCTestCase {
    func testGraphDocumentCodableRoundTrip() throws {
        let node = FolderNode(title: "テスト", note: "本文\n改行あり", colorIndex: 2, x: 1.5, y: -2.5)
        let child = FolderNode(title: "子")
        let link = FolderLink(from: node.id, to: child.id)
        let document = GraphDocument(nodes: [node, child], links: [link])

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(document)
        let decoded = try decoder.decode(GraphDocument.self, from: data)

        XCTAssertEqual(decoded.nodes.map(\.id), document.nodes.map(\.id))
        XCTAssertEqual(decoded.nodes.first?.title, "テスト")
        XCTAssertEqual(decoded.nodes.first?.note, "本文\n改行あり")
        XCTAssertEqual(decoded.nodes.first?.colorIndex, 2)
        XCTAssertEqual(decoded.links, document.links)
    }

    func testBrokenFileFallsBackToEmpty() async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("natto_broken_\(UUID().uuidString).json")
        try? "not json at all".data(using: .utf8)?.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let store = await GraphStore(fileURL: url, seedIfEmpty: false)
        let nodes = await store.nodes
        XCTAssertTrue(nodes.isEmpty, "壊れたファイルでもクラッシュせず空で起動する")
    }
}
