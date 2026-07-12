import XCTest
import SwiftData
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

    private func makeInMemoryContainer() -> ModelContainer {
        let schema = Schema([FolderNodeRecord.self, FolderLinkRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try! ModelContainer(for: schema, configurations: [config])
    }

    func testLegacyJSONImportMigratesData() async throws {
        // 旧バージョンのJSON保存ファイルを用意
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("natto_legacy_\(UUID().uuidString).json")
        let importedURL = url.appendingPathExtension("imported")
        defer {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: importedURL)
        }

        let node = FolderNode(title: "移行元", note: "旧データ", x: 10, y: 20)
        let child = FolderNode(title: "子")
        let document = GraphDocument(nodes: [node, child], links: [FolderLink(from: node.id, to: child.id)])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(document).write(to: url)

        let container = makeInMemoryContainer()
        let store = await GraphStore(container: container, legacyFileURL: url, seedIfEmpty: false)

        let nodes = await store.nodes
        let links = await store.links
        XCTAssertEqual(nodes.count, 2, "旧JSONのノードが取り込まれる")
        XCTAssertEqual(links.count, 1)
        XCTAssertEqual(nodes.first?.title, "移行元")
        XCTAssertEqual(nodes.first?.note, "旧データ")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path), "取り込み後は元ファイルがリネームされる")
        XCTAssertTrue(FileManager.default.fileExists(atPath: importedURL.path))

        // 同じコンテナで再起動 → SwiftData から復元される(再取り込みではない)
        let reloaded = await GraphStore(container: container, legacyFileURL: url, seedIfEmpty: false)
        let reloadedNodes = await reloaded.nodes
        XCTAssertEqual(reloadedNodes.count, 2)
    }

    func testBrokenLegacyFileFallsBackToEmpty() async {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("natto_broken_\(UUID().uuidString).json")
        try? "not json at all".data(using: .utf8)?.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let store = await GraphStore(container: makeInMemoryContainer(), legacyFileURL: url, seedIfEmpty: false)
        let nodes = await store.nodes
        XCTAssertTrue(nodes.isEmpty, "壊れた旧JSONでもクラッシュせず空で起動する")
    }
}
