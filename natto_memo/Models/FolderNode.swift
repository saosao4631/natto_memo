import Foundation

/// グラフ上の1ノード。「メモ」ではなく「フォルダ」として扱う。
/// タイトルとメモ本文を持ち、リンクで他のフォルダと親子関係を結ぶ。
struct FolderNode: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var title: String
    var note: String
    var colorIndex: Int
    var createdAt: Date
    var updatedAt: Date
    /// 力学レイアウトが落ち着いたときのワールド座標(永続化用)
    var x: Double
    var y: Double

    init(
        id: UUID = UUID(),
        title: String,
        note: String = "",
        colorIndex: Int = 0,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        x: Double = 0,
        y: Double = 0
    ) {
        self.id = id
        self.title = title
        self.note = note
        self.colorIndex = colorIndex
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.x = x
        self.y = y
    }
}

/// フォルダ間の親子リンク(from = 親, to = 子)
struct FolderLink: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var from: UUID
    var to: UUID

    init(id: UUID = UUID(), from: UUID, to: UUID) {
        self.id = id
        self.from = from
        self.to = to
    }
}

/// 保存ファイルのスナップショット
struct GraphDocument: Codable, Equatable {
    var nodes: [FolderNode]
    var links: [FolderLink]

    static let empty = GraphDocument(nodes: [], links: [])
}
