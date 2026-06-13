import Foundation

class MemoGraph: ObservableObject {
    @Published var memos: [Memo] = []
    @Published var edges: [MemoEdge] = []

    func addMemo(_ memo: Memo) {
        memos.append(memo)
    }

    func updateMemo(_ memo: Memo) {
        guard let idx = memos.firstIndex(where: { $0.id == memo.id }) else { return }
        memos[idx] = memo
    }

    func connect(parent: UUID, child: UUID) {
        let alreadyConnected = edges.contains {
            ($0.parentID == parent && $0.childID == child) ||
            ($0.parentID == child && $0.childID == parent)
        }
        guard !alreadyConnected else { return }
        edges.append(MemoEdge(parent: parent, child: child))
    }

    func disconnect(edgeID: UUID) {
        edges.removeAll { $0.id == edgeID }
    }

    func edges(for memoID: UUID) -> [MemoEdge] {
        edges.filter { $0.parentID == memoID || $0.childID == memoID }
    }
}
