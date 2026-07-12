import Foundation
import SwiftData

/// SwiftData の永続化レコード。
/// アプリ内では従来どおり値型の FolderNode / FolderLink(struct)を「真実」として扱い、
/// このレコードは GraphStore の保存・読み込み時にだけ相互変換される。
/// CloudKit は設定しないため、データは端末内のローカル SQLite にのみ保存される。
@Model
final class FolderNodeRecord {
    @Attribute(.unique) var id: UUID
    var title: String
    var note: String
    var colorIndex: Int
    var createdAt: Date
    var updatedAt: Date
    var x: Double
    var y: Double

    init(from node: FolderNode) {
        id = node.id
        title = node.title
        note = node.note
        colorIndex = node.colorIndex
        createdAt = node.createdAt
        updatedAt = node.updatedAt
        x = node.x
        y = node.y
    }

    func update(from node: FolderNode) {
        title = node.title
        note = node.note
        colorIndex = node.colorIndex
        createdAt = node.createdAt
        updatedAt = node.updatedAt
        x = node.x
        y = node.y
    }

    var asNode: FolderNode {
        FolderNode(
            id: id,
            title: title,
            note: note,
            colorIndex: colorIndex,
            createdAt: createdAt,
            updatedAt: updatedAt,
            x: x,
            y: y
        )
    }
}

@Model
final class FolderLinkRecord {
    @Attribute(.unique) var id: UUID
    var from: UUID
    var to: UUID

    init(from link: FolderLink) {
        id = link.id
        from = link.from
        to = link.to
    }

    var asLink: FolderLink {
        FolderLink(id: id, from: from, to: to)
    }
}
