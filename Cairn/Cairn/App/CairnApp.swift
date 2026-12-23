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
                    // guerrilladash://connect: an iOS Shortcuts automation opens this on joining the dash Wi-Fi.
                    if url.host == "connect" {
                        if let ssid = UserDefaults.standard.string(forKey: "dashSSID"), ssid.count > 3,
                           [.idle, .error].contains(controller.connState) {
                            controller.connect(ssid: ssid)
                        }
                        return
                    }
                    // Spotify authorization callback (guerrilladash://callback)
                    controller.nowPlaying.handleOpenURL(url)
                }
                .preferredColorScheme(AppAppearance(rawValue: appearanceRaw)?.colorScheme)
                .onAppear { controller.data = appData }
        }
    }
}
