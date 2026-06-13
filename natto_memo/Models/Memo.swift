import Foundation

struct Memo: Identifiable, Codable, Equatable {
    let id: UUID
    var content: String
    var positionX: Double
    var positionY: Double
    var radius: Double

    init(
        id: UUID = UUID(),
        content: String = "",
        positionX: Double = 0,
        positionY: Double = 0,
        radius: Double = 50
    ) {
        self.id = id
        self.content = content
        self.positionX = positionX
        self.positionY = positionY
        self.radius = radius
    }
}

struct MemoEdge: Identifiable, Codable, Equatable {
    let id: UUID
    let parentID: UUID
    let childID: UUID

    init(parent: UUID, child: UUID) {
        self.id = UUID()
        self.parentID = parent
        self.childID = child
    }
}
