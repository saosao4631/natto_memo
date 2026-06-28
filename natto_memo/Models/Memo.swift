import Foundation

struct Memo: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var content: String
    var positionX: Double
    var positionY: Double
    var radius: Double

    init(
        id: UUID = UUID(),
        title: String = "",
        content: String = "",
        positionX: Double = 0,
        positionY: Double = 0,
        radius: Double = 50
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.positionX = positionX
        self.positionY = positionY
        self.radius = radius
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id         = try c.decode(UUID.self,   forKey: .id)
        title      = (try? c.decode(String.self, forKey: .title)) ?? ""
        content    = try c.decode(String.self,  forKey: .content)
        positionX  = try c.decode(Double.self,  forKey: .positionX)
        positionY  = try c.decode(Double.self,  forKey: .positionY)
        radius     = try c.decode(Double.self,  forKey: .radius)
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
