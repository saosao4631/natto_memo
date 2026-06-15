import SwiftUI
import SpriteKit

// Keeps the scene alive across ContentView re-renders (e.g. sidebar toggle)
private final class SceneHolder: ObservableObject {
    var scene: GraphScene?

    func get(store: MemoStore, size: CGSize) -> GraphScene {
        if let s = scene { return s }  // resizeFill handles size changes; don't override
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

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                // 1. SpriteKit canvas
                SpriteView(scene: sceneHolder.get(store: store, size: geo.size))
                    .ignoresSafeArea()

                // 2. Left-edge swipe zone (20 pt wide, transparent)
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

                // 3. Dim overlay & sidebar (conditional)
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

                    MemoListSidebar(graph: store.graph, isOpen: $sidebarOpen)
                        .frame(width: min(geo.size.width * 0.78, 320))
                        .transition(.move(edge: .leading))
                        .zIndex(2)
                }

                // 4. Hamburger button – always on top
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
    }
}

// MARK: - MemoListSidebar

struct MemoListSidebar: View {
    @ObservedObject var graph: MemoGraph
    @Binding var isOpen: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Text("メモ一覧")
                    .font(.title3.bold())
                    .foregroundStyle(.white)
                Spacer()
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

            if graph.memos.isEmpty {
                Spacer()
                Text("メモがありません")
                    .foregroundStyle(.white.opacity(0.4))
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(graph.memos) { memo in
                            MemoListRow(memo: memo)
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
            Text(memo.content.isEmpty ? "（空のメモ）" : memo.content)
                .foregroundStyle(memo.content.isEmpty ? .white.opacity(0.3) : .white.opacity(0.88))
                .font(.body)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
