import SwiftUI
import SpriteKit

struct ContentView: View {
    @EnvironmentObject private var store: MemoStore

    var body: some View {
        GeometryReader { geo in
            SpriteView(scene: makeScene(size: geo.size))
                .ignoresSafeArea()
        }
    }

    private func makeScene(size: CGSize) -> GraphScene {
        let scene = GraphScene(store: store)
        scene.size = size
        scene.scaleMode = .resizeFill
        return scene
    }
}
