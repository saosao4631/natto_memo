import SwiftUI

@main
struct natto_memoApp: App {
    @StateObject private var store = MemoStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
        }
    }
}
