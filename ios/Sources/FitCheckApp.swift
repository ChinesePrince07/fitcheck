/* FitCheck for iPhone — the mirror. You fill the screen; the outfit sits in a
   tray at your thumb; the closet, the docket and the settings are sheets.
   Two surfaces total: the mirror and the reel. */

import SwiftUI
import UIKit

/// Hands the background-URLSession wake completion handler to GenSession.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        GenSession.shared.backgroundCompletionHandler = completionHandler
    }
}

@main
struct FitCheckApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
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
        Group {
            if store.photos.isEmpty {
                FirstRunView()
            } else {
                MirrorView()
            }
        }
        .fullScreenCover(isPresented: $store.showGenerating) { GeneratingView() }
        .fullScreenCover(isPresented: $store.showReel) {
            ReelView(ids: store.reelFresh ?? store.looks.map { $0.id },
                     startId: store.reelBrowseStart,
                     fresh: store.reelFresh != nil)
                .onDisappear { store.reelFresh = nil; store.reelBrowseStart = nil }
        }
        .sheet(item: $store.tourDocketLook) { look in DocketView(look: look) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, store.syncEnabled { Task { await store.syncNow(silent: true) } }
        }
        .task {
            if DemoTour.shotsRequested { await DemoTour.run(store) }
            else if DemoTour.demoRequested { DemoTour.seed(store) }
        }
    }
}
