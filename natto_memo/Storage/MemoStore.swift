import Foundation
import Combine

class MemoStore: ObservableObject {
    let graph = MemoGraph()
    let memoTapPublisher = PassthroughSubject<Memo, Never>()

    private var cancellables: Set<AnyCancellable> = []

    private let saveURL: URL = FileManager.default
        .urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("natto_graph.json")

    init() {
        load()
        graph.objectWillChange
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.save() }
            .store(in: &cancellables)
    }

    private func save() {
        let snapshot = GraphSnapshot(memos: graph.memos, edges: graph.edges)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: saveURL)
    }

    private func load() {
        guard
            let data = try? Data(contentsOf: saveURL),
            let snapshot = try? JSONDecoder().decode(GraphSnapshot.self, from: data)
        else {
            seedInitialData()
            return
        }
        graph.memos = snapshot.memos
        graph.edges = snapshot.edges
    }

    private func seedInitialData() {
        graph.addMemo(Memo(title: "最初のメモ", content: "", positionX: 200, positionY: 400, radius: 60))
        graph.addMemo(Memo(title: "アイデア",  content: "", positionX: 380, positionY: 250, radius: 45))
    }
}

private struct GraphSnapshot: Codable {
    let memos: [Memo]
    let edges: [MemoEdge]
}
