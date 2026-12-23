import SwiftUI

@main
struct CairnApp: App {
    @AppStorage("appAppearance") private var appearanceRaw = AppAppearance.system.rawValue
    @StateObject private var appData = AppData()
    @StateObject private var wallpaperStore = DashWallpaperStore()
    @StateObject private var controller = DashController()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appData)
                .environmentObject(wallpaperStore)
                .environmentObject(controller)
                .onOpenURL { url in
                    // Spotify authorization callback (guerrilladash://callback)
                    controller.nowPlaying.handleOpenURL(url)
                }
                .preferredColorScheme(AppAppearance(rawValue: appearanceRaw)?.colorScheme)
                .onAppear { controller.data = appData }
        }
    }
}
