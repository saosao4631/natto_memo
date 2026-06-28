import SwiftUI
import SpriteKit

private final class SceneHolder: ObservableObject {
    var scene: GraphScene?

    func get(store: MemoStore, size: CGSize) -> GraphScene {
        if let s = scene { return s }
        let s = GraphScene(store: store)
        s.size = size
        s.scaleMode = .resizeFill
        scene = s
        return s
    }
}

// MARK: - ContentView

struct ContentView: View {
    @EnvironmentObject private var store: MemoStore
    @StateObject private var sceneHolder = SceneHolder()
    @State private var sidebarOpen = false
    @State private var selectedMemo: Memo?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                // 1. SpriteKit canvas
                SpriteView(scene: sceneHolder.get(store: store, size: geo.size))
                    .ignoresSafeArea()

                // 2. Left-edge swipe zone
                Color.clear
                    .frame(width: 20)
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .gesture(
                        DragGesture(minimumDistance: 20, coordinateSpace: .local)
                            .onEnded { val in
                                guard !sidebarOpen, val.translation.width > 40 else { return }
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                    sidebarOpen = true
                                }
                            }
                    )

                // 3. Dim overlay & sidebar
                if sidebarOpen {
                    Color.black.opacity(0.45)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                sidebarOpen = false
                            }
                        }
                        .transition(.opacity)
                        .zIndex(1)

                    MemoListSidebar(isOpen: $sidebarOpen)
                        .frame(width: min(geo.size.width * 0.78, 320))
                        .transition(.move(edge: .leading))
                        .zIndex(2)
                }

                // 4. Hamburger button
                VStack {
                    HStack {
                        Button {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                sidebarOpen.toggle()
                            }
                        } label: {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(.ultraThinMaterial)
                                .clipShape(Circle())
                        }
                        Spacer()
                    }
                    .padding(.leading, 16)
                    .padding(.top, 8)
                    Spacer()
                }
                .zIndex(3)
            }
        }
        .sheet(item: $selectedMemo) { memo in
            MemoDetailView(memo: memo)
                .environmentObject(store)
        }
        .onReceive(store.memoTapPublisher) { memo in
            selectedMemo = memo
        }
    }
}

// MARK: - MemoListSidebar

struct MemoListSidebar: View {
    @EnvironmentObject private var store: MemoStore
    @Binding var isOpen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Text("メモ一覧")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Spacer()
                // 新規作成
                Button {
                    let memo = Memo(
                        title: "",
                        content: "",
                        positionX: Double.random(in: 120...280),
                        positionY: Double.random(in: 300...600),
                        radius: 55
                    )
                    store.graph.addMemo(memo)
                    store.memoTapPublisher.send(memo)
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        isOpen = false
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(.white.opacity(0.12))
                        .clipShape(Circle())
                }
                // 閉じる
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        isOpen = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 30, height: 30)
                        .background(.white.opacity(0.1))
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            Divider().overlay(Color.white.opacity(0.15))

            if store.graph.memos.isEmpty {
                Spacer()
                Text("メモがありません")
                    .foregroundStyle(.white.opacity(0.4))
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(store.graph.memos) { memo in
                            MemoListRow(memo: memo)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    store.memoTapPublisher.send(memo)
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                        isOpen = false
                                    }
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        store.graph.memos.removeAll { $0.id == memo.id }
                                        store.graph.edges.removeAll {
                                            $0.parentID == memo.id || $0.childID == memo.id
                                        }
                                    } label: {
                                        Label("削除", systemImage: "trash")
                                    }
                                }
                            Divider().overlay(Color.white.opacity(0.08))
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
        .background(Color(white: 0.09).ignoresSafeArea())
    }
}

// MARK: - MemoListRow

private struct MemoListRow: View {
    let memo: Memo

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(.white.opacity(0.25))
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 2) {
                let displayTitle = memo.title.isEmpty
                    ? (memo.content.components(separatedBy: "\n").first ?? "")
                    : memo.title
                Text(displayTitle.isEmpty ? "（空のメモ）" : displayTitle)
                    .foregroundStyle(displayTitle.isEmpty ? .white.opacity(0.3) : .white.opacity(0.92))
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if !memo.title.isEmpty, !memo.content.isEmpty {
                    Text(memo.content)
                        .foregroundStyle(.white.opacity(0.5))
                        .font(.caption)
                        .lineLimit(1)
                }
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.3))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
