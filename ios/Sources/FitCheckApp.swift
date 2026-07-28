/* FitCheck for iPhone — rails to choose from, a sheet to decide on,
   a swing tag carrying name and price through both. */

import SwiftUI

@main
struct FitCheckApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(T.tint)
                .preferredColorScheme(store.colorScheme)
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            RailsView()
                .tabItem { Label("Rails", systemImage: "tshirt") }
            SheetView()
                .tabItem { Label("Sheet", systemImage: "square.grid.3x2") }
            YouView()
                .tabItem { Label("You", systemImage: "person.crop.circle") }
        }
        .fullScreenCover(isPresented: $store.showGenerating) { GeneratingView() }
        .fullScreenCover(isPresented: Binding(
            get: { store.viewingLookId != nil },
            set: { if !$0 { store.viewingLookId = nil } }
        )) {
            ResultView(startId: store.viewingLookId ?? "")
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, store.syncEnabled { Task { await store.syncNow(silent: true) } }
        }
    }
}
