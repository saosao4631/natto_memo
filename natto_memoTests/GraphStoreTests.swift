import XCTest
import SwiftData
@testable import natto_memo

@MainActor
final class GraphStoreTests: XCTestCase {
    private var container: ModelContainer!
    /// 実在しないパスを渡して、テスト実行ホストの実データが旧JSON移行として取り込まれるのを防ぐ
    private var missingLegacyURL: URL!

    override func setUp() {
        super.setUp()
        let schema = Schema([FolderNodeRecord.self, FolderLinkRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        container = try! ModelContainer(for: schema, configurations: [config])
        missingLegacyURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("natto_missing_\(UUID().uuidString).json")
    }

    override func tearDown() {
        container = nil
        super.tearDown()
    }

    private func makeStore(seed: Bool = false) -> GraphStore {
        GraphStore(container: container, legacyFileURL: missingLegacyURL, seedIfEmpty: seed)
    }

    // MARK: - CRUD

    func testAddNodeWithoutParent() {
        let store = makeStore()
        let node = store.addNode(title: "ルート", at: CGPoint(x: 10, y: 20))

        XCTAssertEqual(store.nodes.count, 1)
        XCTAssertEqual(node.title, "ルート")
        XCTAssertTrue(store.links.isEmpty)
    }

    func testAddChildCreatesLink() {
        let store = makeStore()
        let parent = store.addNode(title: "親", at: .zero)
        let child = store.addNode(title: "子", at: .zero, parent: parent.id)

        XCTAssertEqual(store.links.count, 1)
        XCTAssertEqual(store.children(of: parent.id).map(\.id), [child.id])
        XCTAssertEqual(store.parents(of: child.id).map(\.id), [parent.id])
        XCTAssertEqual(child.colorIndex, parent.colorIndex, "子は親の色を継承する")
    }

    func testUpdateNode() {
        let store = makeStore()
        let node = store.addNode(title: "旧タイトル", at: .zero)
        store.updateNode(node.id, title: "新タイトル", note: "本文", colorIndex: 3)

        let updated = store.node(node.id)!
        XCTAssertEqual(updated.title, "新タイトル")
        XCTAssertEqual(updated.note, "本文")
        XCTAssertEqual(updated.colorIndex, 3)
        XCTAssertGreaterThanOrEqual(updated.updatedAt, updated.createdAt)
    }

    func testDeleteNodeRemovesLinksButKeepsChildren() {
        let store = makeStore()
        let parent = store.addNode(title: "親", at: .zero)
        let child = store.addNode(title: "子", at: .zero, parent: parent.id)

        store.deleteNode(parent.id)

        XCTAssertNil(store.node(parent.id))
        XCTAssertNotNil(store.node(child.id), "子フォルダ自体は残る")
        XCTAssertTrue(store.links.isEmpty, "関係するリンクは消える")
    }

    // MARK: - リンク

    func testLinkRejectsSelfAndDuplicates() {
        let store = makeStore()
        let a = store.addNode(title: "A", at: .zero)
        let b = store.addNode(title: "B", at: .zero)

        XCTAssertFalse(store.linkNodes(parent: a.id, child: a.id), "自己リンクは不可")
        XCTAssertTrue(store.linkNodes(parent: a.id, child: b.id))
        XCTAssertFalse(store.linkNodes(parent: a.id, child: b.id), "重複リンクは不可")
        XCTAssertFalse(store.linkNodes(parent: b.id, child: a.id), "逆向きの重複も不可")
        XCTAssertEqual(store.links.count, 1)
    }

    func testUnlinkRemovesOnlyThatLink() {
        let store = makeStore()
        let hub = store.addNode(title: "ハブ", at: .zero)
        let a = store.addNode(title: "A", at: .zero, parent: hub.id)
        let b = store.addNode(title: "B", at: .zero, parent: hub.id)

        let linkToA = store.links.first { $0.to == a.id }!
        store.unlink(linkToA.id)

        XCTAssertEqual(store.links.count, 1, "指定したリンクだけが消える")
        XCTAssertEqual(store.neighbors(of: hub.id), [b.id])
        XCTAssertNotNil(store.node(a.id), "切断されてもノード自体は残る")
    }

    func testNeighborsAndDegree() {
        let store = makeStore()
        let hub = store.addNode(title: "ハブ", at: .zero)
        let a = store.addNode(title: "A", at: .zero, parent: hub.id)
        let b = store.addNode(title: "B", at: .zero, parent: hub.id)

        XCTAssertEqual(store.degree(of: hub.id), 2)
        XCTAssertEqual(store.degree(of: a.id), 1)
        XCTAssertEqual(store.neighbors(of: hub.id), [a.id, b.id])
    }

    // MARK: - 取り消し(Undo)

    func testUndoRestoresCutLink() {
        let store = makeStore()
        let hub = store.addNode(title: "ハブ", at: .zero)
        let a = store.addNode(title: "A", at: .zero, parent: hub.id)

        store.unlink(store.links[0].id)
        XCTAssertTrue(store.links.isEmpty)
        XCTAssertNotNil(store.pendingUndo, "切断後は取り消しが提示される")

        store.undo()
        XCTAssertEqual(store.links.count, 1, "切断したリンクが復元される")
        XCTAssertEqual(store.neighbors(of: hub.id), [a.id])
        XCTAssertNil(store.pendingUndo, "取り消し後は退避データが消える")
    }

    func testUndoCoalescesConsecutiveCuts() {
        let store = makeStore()
        let hub = store.addNode(title: "ハブ", at: .zero)
        store.addNode(title: "A", at: .zero, parent: hub.id)
        store.addNode(title: "B", at: .zero, parent: hub.id)

        // スワイプで2本まとめて切った状況
        store.unlink(store.links[0].id)
        store.unlink(store.links[0].id)
        XCTAssertTrue(store.links.isEmpty)

        store.undo()
        XCTAssertEqual(store.links.count, 2, "連続切断は1回の取り消しで全部戻る")
    }

    func testUndoRestoresDeletedNodeWithLinks() {
        let store = makeStore()
        let parent = store.addNode(title: "親", at: CGPoint(x: 5, y: 6))
        let child = store.addNode(title: "子", at: .zero, parent: parent.id)

        store.deleteNode(parent.id)
        XCTAssertNil(store.node(parent.id))

        store.undo()
        XCTAssertNotNil(store.node(parent.id), "削除したノードが復元される")
        XCTAssertEqual(store.links.count, 1, "ノードに付いていたリンクも復元される")
        XCTAssertEqual(store.parents(of: child.id).map(\.id), [parent.id])
    }

    func testClearUndoDiscardsPendingAction() {
        let store = makeStore()
        let parent = store.addNode(title: "親", at: .zero)
        store.addNode(title: "子", at: .zero, parent: parent.id)

        store.unlink(store.links[0].id)
        store.clearUndo()

        XCTAssertNil(store.pendingUndo)
        store.undo()
        XCTAssertTrue(store.links.isEmpty, "破棄後の undo は何もしない")
    }

    func testUndoSkipsLinkWhoseEndpointIsGone() {
        let store = makeStore()
        let parent = store.addNode(title: "親", at: .zero)
        let child = store.addNode(title: "子", at: .zero, parent: parent.id)

        store.unlink(store.links[0].id)
        store.deleteNode(child.id) // pendingUndo は削除の内容に置き換わる
        store.undo()

        XCTAssertNotNil(store.node(child.id))
        // 削除前に切断済みだったリンクまでは戻らない
        XCTAssertTrue(store.links.isEmpty)
    }

    // MARK: - エクスポート

    func testExportMarkdownBuildsHierarchyWithNotes() {
        let store = makeStore()
        let root = store.addNode(title: "ルート", note: "1行目\n2行目", at: .zero)
        let child = store.addNode(title: "子", at: .zero, parent: root.id)
        store.addNode(title: "孫", at: .zero, parent: child.id)

        let md = store.exportMarkdown()
        let lines = md.split(separator: "\n").map(String.init)

        XCTAssertEqual(lines[0], "# natto memo")
        XCTAssertTrue(lines.contains("- **ルート**"))
        XCTAssertTrue(lines.contains("  1行目"), "メモ本文はインデントされて含まれる")
        XCTAssertTrue(lines.contains("  2行目"))
        XCTAssertTrue(lines.contains("  - **子**"), "子は1段深い")
        XCTAssertTrue(lines.contains("    - **孫**"), "孫は2段深い")
    }

    func testExportMarkdownIncludesOrphanAndUntitled() {
        let store = makeStore()
        store.addNode(title: "", at: .zero)

        let md = store.exportMarkdown()
        XCTAssertTrue(md.contains("- **無題**"), "孤立・無題ノードもルートとして出力される")
    }

    func testExportMarkdownSurvivesCycle() {
        let store = makeStore()
        let a = store.addNode(title: "A", at: .zero)
        let b = store.addNode(title: "B", at: .zero, parent: a.id)
        store.linkNodes(parent: b.id, child: a.id) // A→B→A の循環

        let md = store.exportMarkdown()
        XCTAssertTrue(md.contains("**A**"))
        XCTAssertTrue(md.contains("**B**"))
        // 循環しても各ノードは1回だけ出力される
        XCTAssertEqual(md.components(separatedBy: "**A**").count - 1, 1)
    }

    // MARK: - 検索

    func testSearchMatchesTitleAndNote() {
        let store = makeStore()
        let byTitle = store.addNode(title: "買い物リスト", at: .zero)
        let byNote = store.addNode(title: "その他", note: "買い物メモ", at: .zero)
        store.addNode(title: "無関係", at: .zero)

        let hits = store.matches(query: "買い物")
        XCTAssertEqual(hits, [byTitle.id, byNote.id])
        XCTAssertTrue(store.matches(query: "  ").isEmpty, "空白のみの検索はヒットなし")
    }

    // MARK: - 永続化

    func testSaveAndLoadRoundTrip() {
        let store = makeStore()
        let parent = store.addNode(title: "永続化テスト", note: "内容", at: CGPoint(x: 12, y: -34))
        store.addNode(title: "子", at: .zero, parent: parent.id)
        store.saveNow()

        let reloaded = GraphStore(container: container, legacyFileURL: missingLegacyURL, seedIfEmpty: false)
        XCTAssertEqual(reloaded.nodes.count, 2)
        XCTAssertEqual(reloaded.links.count, 1)
        XCTAssertEqual(reloaded.node(parent.id)?.title, "永続化テスト")
        XCTAssertEqual(reloaded.node(parent.id)?.note, "内容")
    }

    func testCommitPositionsPersistsCoordinates() {
        let store = makeStore()
        let node = store.addNode(title: "位置", at: .zero)
        store.commitPositions([node.id: CGPoint(x: 111, y: -222)])
        store.saveNow()

        let reloaded = GraphStore(container: container, legacyFileURL: missingLegacyURL, seedIfEmpty: false)
        XCTAssertEqual(reloaded.node(node.id)?.x ?? 0, 111, accuracy: 0.001)
        XCTAssertEqual(reloaded.node(node.id)?.y ?? 0, -222, accuracy: 0.001)
    }

    func testSeedCreatesInitialGraph() {
        let store = makeStore(seed: true)
        XCTAssertFalse(store.nodes.isEmpty, "初回起動はサンプルデータを生成する")
        XCTAssertFalse(store.links.isEmpty)

        let reloaded = GraphStore(container: container, legacyFileURL: missingLegacyURL, seedIfEmpty: true)
        XCTAssertEqual(reloaded.nodes.count, store.nodes.count, "2回目以降は再シードしない")
    }
}
