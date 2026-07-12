import Foundation
import CoreGraphics
import SwiftData

/// フォルダグラフの状態管理と SwiftData 永続化。
/// アプリ内の「真実」は値型の nodes / links 配列で、SwiftData のレコードとは
/// 保存・読み込み時にだけ相互変換する(View がレコードに依存しない)。
/// ModelContainer を注入できるので単体テストはインメモリで回せる。
/// CloudKit は使わないため、データは端末内のローカル SQLite にのみ保存される。
@MainActor
final class GraphStore: ObservableObject {
    /// 直前の破壊的操作(切断・削除)を1回だけ取り消すための退避データ。
    /// id はトーストの再表示タイマーをリセットするために毎回更新する。
    struct PendingUndo: Identifiable, Equatable {
        let id: UUID
        var label: String
        var nodes: [FolderNode]
        var links: [FolderLink]
    }

    @Published private(set) var nodes: [FolderNode] = []
    @Published private(set) var links: [FolderLink] = [] {
        didSet { degreeCache = nil }
    }
    @Published private(set) var pendingUndo: PendingUndo?

    /// degree は描画で毎フレーム・全ノード分呼ばれるためキャッシュする(リンク変更で無効化)
    private var degreeCache: [UUID: Int]?

    private let container: ModelContainer
    private let context: ModelContext
    /// 旧バージョン(JSONファイル保存)からの移行元
    private let legacyFileURL: URL
    private var saveTask: Task<Void, Never>?

    init(container: ModelContainer? = nil, legacyFileURL: URL? = nil, seedIfEmpty: Bool = true) {
        self.container = container ?? Self.makeDefaultContainer()
        self.context = ModelContext(self.container)
        self.legacyFileURL = legacyFileURL ?? FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("natto_graph_v2.json")
        // UIテストを毎回シード状態から始めるためのリセットフラグ
        if CommandLine.arguments.contains("-uitest-reset") {
            try? context.delete(model: FolderNodeRecord.self)
            try? context.delete(model: FolderLinkRecord.self)
            try? context.save()
            try? FileManager.default.removeItem(at: self.legacyFileURL)
        }
        load()
        if nodes.isEmpty {
            importLegacyJSONIfNeeded()
        }
        if nodes.isEmpty && seedIfEmpty {
            seed()
            saveNow()
        }
    }

    /// 端末ローカルのみの標準コンテナ(CloudKit なし)。
    /// 生成に失敗したらインメモリで起動し、クラッシュより「保存されない」を選ぶ。
    private static func makeDefaultContainer() -> ModelContainer {
        let schema = Schema([FolderNodeRecord.self, FolderLinkRecord.self])
        do {
            return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema)])
        } catch {
            print("GraphStore: 永続コンテナの生成に失敗、インメモリで起動します: \(error)")
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try! ModelContainer(for: schema, configurations: [fallback])
        }
    }

    // MARK: - 参照

    func node(_ id: UUID) -> FolderNode? {
        nodes.first { $0.id == id }
    }

    func neighbors(of id: UUID) -> Set<UUID> {
        var result: Set<UUID> = []
        for link in links {
            if link.from == id { result.insert(link.to) }
            if link.to == id { result.insert(link.from) }
        }
        return result
    }

    func degree(of id: UUID) -> Int {
        if degreeCache == nil {
            var cache: [UUID: Int] = [:]
            for link in links {
                cache[link.from, default: 0] += 1
                cache[link.to, default: 0] += 1
            }
            degreeCache = cache
        }
        return degreeCache?[id] ?? 0
    }

    func children(of id: UUID) -> [FolderNode] {
        let childIDs = links.filter { $0.from == id }.map(\.to)
        return childIDs.compactMap { node($0) }
    }

    func parents(of id: UUID) -> [FolderNode] {
        let parentIDs = links.filter { $0.to == id }.map(\.from)
        return parentIDs.compactMap { node($0) }
    }

    var edgePairs: [(UUID, UUID)] {
        links.map { ($0.from, $0.to) }
    }

    // MARK: - 変更

    @discardableResult
    func addNode(title: String, note: String = "", at point: CGPoint, parent: UUID? = nil) -> FolderNode {
        let colorIndex: Int
        if let parent, let parentNode = node(parent) {
            colorIndex = parentNode.colorIndex
        } else {
            colorIndex = nodes.count % 6
        }
        let newNode = FolderNode(
            title: title,
            note: note,
            colorIndex: colorIndex,
            x: point.x + .random(in: -20...20),
            y: point.y + .random(in: -20...20)
        )
        nodes.append(newNode)
        if let parent {
            links.append(FolderLink(from: parent, to: newNode.id))
        }
        scheduleSave()
        return newNode
    }

    func updateNode(_ id: UUID, title: String? = nil, note: String? = nil, colorIndex: Int? = nil) {
        guard let index = nodes.firstIndex(where: { $0.id == id }) else { return }
        if let title { nodes[index].title = title }
        if let note { nodes[index].note = note }
        if let colorIndex { nodes[index].colorIndex = colorIndex }
        nodes[index].updatedAt = .now
        scheduleSave()
    }

    func deleteNode(_ id: UUID) {
        guard let removed = node(id) else { return }
        let removedLinks = links.filter { $0.from == id || $0.to == id }
        nodes.removeAll { $0.id == id }
        links.removeAll { $0.from == id || $0.to == id }
        let name = removed.title.isEmpty ? "無題" : removed.title
        pendingUndo = PendingUndo(id: UUID(), label: "「\(name)」を削除しました", nodes: [removed], links: removedLinks)
        scheduleSave()
    }

    /// 親子リンクを張る。自己リンク・重複(向き問わず)は無視。
    @discardableResult
    func linkNodes(parent: UUID, child: UUID) -> Bool {
        guard parent != child,
              node(parent) != nil, node(child) != nil,
              !links.contains(where: {
                  ($0.from == parent && $0.to == child) || ($0.from == child && $0.to == parent)
              })
        else { return false }
        links.append(FolderLink(from: parent, to: child))
        scheduleSave()
        return true
    }

    func unlink(_ linkID: UUID) {
        guard let index = links.firstIndex(where: { $0.id == linkID }) else { return }
        let removed = links.remove(at: index)
        // 連続スワイプで複数本切ったときは1つの取り消しにまとめる
        if let current = pendingUndo, current.nodes.isEmpty {
            let merged = current.links + [removed]
            pendingUndo = PendingUndo(id: UUID(), label: "リンクを\(merged.count)本切断しました", nodes: [], links: merged)
        } else {
            pendingUndo = PendingUndo(id: UUID(), label: "リンクを切断しました", nodes: [], links: [removed])
        }
        scheduleSave()
    }

    /// 直前の破壊的操作を取り消す(切断したリンク・削除したノードを復元)
    func undo() {
        guard let undo = pendingUndo else { return }
        for node in undo.nodes where !nodes.contains(where: { $0.id == node.id }) {
            nodes.append(node)
        }
        for link in undo.links {
            guard node(link.from) != nil, node(link.to) != nil,
                  !links.contains(where: {
                      ($0.from == link.from && $0.to == link.to) || ($0.from == link.to && $0.to == link.from)
                  })
            else { continue }
            links.append(link)
        }
        pendingUndo = nil
        scheduleSave()
    }

    /// 取り消しトーストの期限切れなどで退避データを破棄する
    func clearUndo() {
        pendingUndo = nil
    }

    /// レイアウトが静止したときに座標をまとめて書き戻す
    func commitPositions(_ positions: [UUID: CGPoint]) {
        var changed = false
        for index in nodes.indices {
            guard let p = positions[nodes[index].id] else { continue }
            if abs(nodes[index].x - p.x) > 0.5 || abs(nodes[index].y - p.y) > 0.5 {
                nodes[index].x = p.x
                nodes[index].y = p.y
                changed = true
            }
        }
        if changed { scheduleSave() }
    }

    // MARK: - 検索

    func matches(query: String) -> Set<UUID> {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        return Set(
            nodes
                .filter { $0.title.lowercased().contains(q) || $0.note.lowercased().contains(q) }
                .map(\.id)
        )
    }

    // MARK: - エクスポート

    /// 全メモを Markdown で書き出す。
    /// 親のないフォルダをルートとして階層をリスト化し、メモ本文はその下にインデントして並べる。
    /// 複数親を持つノードは最初の親の下にだけ出し、循環があっても無限ループしない。
    func exportMarkdown() -> String {
        var lines: [String] = ["# natto memo", ""]
        var visited = Set<UUID>()

        func emit(_ node: FolderNode, depth: Int) {
            let indent = String(repeating: "  ", count: depth)
            let name = node.title.isEmpty ? "無題" : node.title
            lines.append("\(indent)- **\(name)**")
            if !node.note.isEmpty {
                for line in node.note.split(separator: "\n", omittingEmptySubsequences: false) {
                    lines.append("\(indent)  \(line)")
                }
            }
            for child in children(of: node.id) where !visited.contains(child.id) {
                visited.insert(child.id)
                emit(child, depth: depth + 1)
            }
        }

        for root in nodes where parents(of: root.id).isEmpty && !visited.contains(root.id) {
            visited.insert(root.id)
            emit(root, depth: 0)
        }
        // 循環のみで構成されどのルートからも辿れないノード
        for node in nodes where !visited.contains(node.id) {
            visited.insert(node.id)
            emit(node, depth: 0)
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - 永続化

    /// 現在の nodes / links を SwiftData レコードへ差分同期して保存する
    func saveNow() {
        saveTask?.cancel()
        do {
            // ノード: 既存レコードを更新、無ければ挿入、配列に無いものは削除
            var nodeRecords = Dictionary(
                uniqueKeysWithValues: try context.fetch(FetchDescriptor<FolderNodeRecord>()).map { ($0.id, $0) }
            )
            for node in nodes {
                if let record = nodeRecords.removeValue(forKey: node.id) {
                    record.update(from: node)
                } else {
                    context.insert(FolderNodeRecord(from: node))
                }
            }
            for orphan in nodeRecords.values { context.delete(orphan) }

            // リンク: 内容が不変(id で同一判定)なので挿入と削除のみ
            var linkRecords = Dictionary(
                uniqueKeysWithValues: try context.fetch(FetchDescriptor<FolderLinkRecord>()).map { ($0.id, $0) }
            )
            for link in links where linkRecords.removeValue(forKey: link.id) == nil {
                context.insert(FolderLinkRecord(from: link))
            }
            for orphan in linkRecords.values { context.delete(orphan) }

            try context.save()
        } catch {
            // 保存失敗はアプリを止めるほどではないのでログのみ
            print("GraphStore save failed: \(error)")
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    private func load() {
        // 作成順で読み込む(JSON時代の配列順と同じ意味論を保つ)
        var nodeDescriptor = FetchDescriptor<FolderNodeRecord>()
        nodeDescriptor.sortBy = [SortDescriptor(\.createdAt)]
        nodes = (try? context.fetch(nodeDescriptor))?.map(\.asNode) ?? []
        links = (try? context.fetch(FetchDescriptor<FolderLinkRecord>()))?.map(\.asLink) ?? []
    }

    /// 旧バージョンの JSON 保存ファイルがあれば一度だけ取り込み、再取り込みを防ぐためリネームする。
    /// 壊れた JSON は無視する(空の状態で起動)。
    private func importLegacyJSONIfNeeded() {
        guard let data = try? Data(contentsOf: legacyFileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let document = try? decoder.decode(GraphDocument.self, from: data) else { return }
        nodes = document.nodes
        links = document.links
        saveNow()
        try? FileManager.default.moveItem(
            at: legacyFileURL,
            to: legacyFileURL.appendingPathExtension("imported")
        )
    }

    // MARK: - 初期データ

    private func seed() {
        let root = addNode(title: "natto memo", note: "ダブルタップで新しいフォルダを作れます", at: .zero)
        let ideas = addNode(title: "アイデア", at: CGPoint(x: -140, y: -80), parent: root.id)
        let work = addNode(title: "仕事", at: CGPoint(x: 150, y: -60), parent: root.id)
        let hobby = addNode(title: "趣味", at: CGPoint(x: 0, y: 160), parent: root.id)
        // ブランチごとに色を分ける(子は作成時に親の色を継承する)
        updateNode(ideas.id, colorIndex: 1)
        updateNode(work.id, colorIndex: 3)
        updateNode(hobby.id, colorIndex: 2)
        addNode(title: "アプリ構想", at: CGPoint(x: -240, y: -160), parent: ideas.id)
        addNode(title: "TODO", at: CGPoint(x: 260, y: -140), parent: work.id)
        addNode(title: "読みたい本", at: CGPoint(x: -90, y: 260), parent: hobby.id)
        addNode(title: "音楽", at: CGPoint(x: 110, y: 250), parent: hobby.id)
    }
}
