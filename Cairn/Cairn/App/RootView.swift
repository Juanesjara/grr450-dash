import SwiftUI

/// Rider tabs = 4 (audit P0-1): Dash, Navigate, Garage (vehicles/fuel/expenses/rides),
/// Settings. Developer surfaces (Logs, Keep-Alive spike, stream diagnostics, test
/// pattern) live under Settings ▸ Diagnostics. Dash tab is badged while disconnected
/// so connection state is visible from any tab.
struct RootView: View {
    @EnvironmentObject var controller: DashController

    private var dashConnected: Bool {
        controller.connState == .ready || controller.connState == .streaming
    }

    var body: some View {
        TabView {
            DashControlView()
                .tabItem { Label("Dash", systemImage: "gauge.with.dots.needle.bottom.50percent") }
                .badge(dashConnected ? 0 : 1)
            NavView()
                .tabItem { Label("Navigate", systemImage: "location.north.line") }
                .badge(controller.nav.isNavigating ? 1 : 0)
            GarageTabView()
                .tabItem { Label("Garage", systemImage: "wrench.and.screwdriver") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .tint(DesignTokens.Colour.accent)
        // Always mounted: the joystick changes the volume through it with the sheet closed.
        .background(HiddenVolumeView().frame(width: 1, height: 1).opacity(0.01)
            .accessibilityHidden(true))
    }
}

enum GarageSection: String, CaseIterable {
    case vehicles = "Vehicles", fuel = "Fuel", expenses = "Expenses", rides = "Rides", wallpaper = "Wallpaper"
}

/// Garage tab: one place for the bike's paperwork (audit proposed structure),
/// segmented to keep each ledger screen intact.
struct GarageTabView: View {
    @State private var section: GarageSection = .vehicles

    var body: some View {
        VStack(spacing: 0) {
            Picker("Garage section", selection: $section) {
                ForEach(GarageSection.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, DesignTokens.Spacing.screen)
            .padding(.vertical, DesignTokens.Spacing.tight)
            .accessibilityLabel("Garage section")

            switch section {
            case .vehicles: GarageView()
            case .fuel: FuelView()
            case .expenses: ExpensesView()
            case .rides: RidesView()
            case .wallpaper: WallpaperView()
            }
        }
    }
}

/// Connect to the dash, run the K1G handshake, and project. Wi-Fi join is
/// automated via DashWiFiManager when the Hotspot entitlement is present
/// (paid program); on a free team it fails gracefully and the manual
/// instructions below remain the fallback.
struct DashControlView: View {
    @EnvironmentObject var controller: DashController
    @EnvironmentObject var wallpaperStore: DashWallpaperStore
    @StateObject private var wifi = DashWiFiManager()
    @AppStorage("dashSSID") private var ssid: String = "RE_"
    @AppStorage("appAppearance") private var appearanceRaw = AppAppearance.system.rawValue
    @State private var showNowPlaying = false

    private var connected: Bool {
        controller.connState == .ready || controller.connState == .streaming
    }
    private var busy: Bool {
        controller.connState == .connecting || controller.connState == .authenticating
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Theme", selection: $appearanceRaw) {
                        ForEach(AppAppearance.allCases, id: \.self) { Text($0.displayName).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .tint(DesignTokens.Colour.accent)
                    .accessibilityLabel("Appearance")
                }

                Section {
                    if wifi.status == .connected && DashWiFiManager.currentSSID() != nil {
                        Label("Joined \(DashWiFiManager.currentSSID() ?? "")", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(DesignTokens.Colour.success)
                    } else {
                        Button {
                            wifi.connect(ssidPrefix: "RE_")
                        } label: {
                            Label("Join dash Wi-Fi automatically", systemImage: "wifi")
                        }
                        .disabled(wifi.status == .requesting)
                        if let e = wifi.error {
                            Text("Auto-join failed (\(e)). Join manually: iOS Settings ▸ Wi-Fi ▸ your RE_ network, password 12345678, then return here.")
                                .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                        } else {
                            Text("…or join manually in iOS Settings ▸ Wi-Fi (RE_ network, password 12345678). It will say “No Internet” — that's normal; cellular keeps running.")
                                .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Step 1 · Dash Wi-Fi")
                }

                Section("Step 2 · Dash SSID") {
                    TextField("RE_XXXXXX", text: $ssid)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text("Type the exact SSID — the dash validates it inside the encrypted handshake.")
                        .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                }

                Section("Music") {
                    if let t = controller.nowPlaying.track {
                        LabeledContent("Now playing", value: "\(t.title) — \(t.artist)")
                    } else {
                        Text("Nothing playing yet").foregroundStyle(.secondary)
                    }
                    Button("Open Now Playing") { showNowPlaying = true }
                }

                Section("Step 3 · Connect (K1G, unicast)") {
                    statusRow
                    if let e = controller.lastError {
                        Label(e, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(DesignTokens.Colour.error).font(DesignTokens.Typography.status)
                    }
                    Button {
                        controller.connect(ssid: ssid)
                    } label: {
                        if busy {
                            HStack { ProgressView(); Text("Connecting…") }
                        } else {
                            Text("Connect + authenticate")
                        }
                    }
                    .disabled(ssid.isEmpty || busy || connected)
                    Button("Disconnect", role: .destructive) { controller.disconnect() }
                        .disabled(!connected && !busy)
                }

                if connected {
                    Section("Step 4 · Project (auto-starts on connect)") {
                        Button("Project wallpaper") {
                            controller.currentWallpaper = wallpaperStore.current
                            controller.project(.wallpaper)
                        }
                        .disabled(wallpaperStore.current == nil)
                        Button("Project music") { controller.project(.music) }
                        Text("Music shows the current song's cover and title. Test pattern and stream diagnostics live in Settings ▸ Diagnostics ▸ Logs.")
                            .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("juanesjarar")
            .sheet(isPresented: $showNowPlaying) {
                NowPlayingSheet(provider: controller.nowPlaying)
                    .presentationDetents([.medium, .large])
            }
            .onAppear {
                if ssid == "RE_", let current = DashWiFiManager.currentSSID(), current.hasPrefix("RE_") {
                    ssid = current
                }
            }
            .onChange(of: wifi.ssid) { newSSID in
                if newSSID.hasPrefix("RE_") { ssid = newSSID }
            }
        }
    }

    @ViewBuilder private var statusRow: some View {
        switch controller.connState {
        case .idle:
            Label("Not connected", systemImage: "circle").foregroundStyle(.secondary)
        case .connecting:
            Label("Connecting…", systemImage: "arrow.clockwise").foregroundStyle(.secondary)
        case .authenticating:
            Label("Authenticating with dash…", systemImage: "lock.shield")
        case .ready, .streaming:
            Label("Connected to dash", systemImage: "checkmark.circle.fill")
                .foregroundStyle(DesignTokens.Colour.success)
        case .error:
            Label("Connection failed", systemImage: "exclamationmark.octagon.fill")
                .foregroundStyle(DesignTokens.Colour.error)
        }
    }
}

/// Phase 1a spike — prove the app keeps ticking with the screen off.
/// Reached via Settings ▸ Diagnostics (no longer a top-level tab).
struct KeepAliveView: View {
    @StateObject private var keepAlive = BackgroundKeepAlive()

    var body: some View {
        Form {
            Section("Background keep-alive spike") {
                LabeledContent("Location auth", value: keepAlive.authStatus)
                LabeledContent("Running", value: keepAlive.isRunning ? "yes" : "no")
                LabeledContent("Ticks", value: "\(keepAlive.tickCount)")
                LabeledContent("Last tick", value: keepAlive.lastTick)
            }
            Section {
                Button("Request Always authorization") { keepAlive.requestAuthorization() }
                Button(keepAlive.isRunning ? "Stop" : "Start") {
                    keepAlive.isRunning ? keepAlive.stop() : keepAlive.start()
                }
            }
            Section {
                Text("Start, then lock the phone for 30+ minutes. If the tick count keeps rising, "
                     + "background streaming with the screen off is viable.")
                    .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Keep-Alive")
    }
}

/// Protocol log + stream diagnostics. Reached via Settings ▸ Diagnostics.
struct LogsView: View {
    @EnvironmentObject var controller: DashController
    @State private var entries: [String] = []
    @State private var stats = (frames: 0, packets: 0)
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        List {
            Section("Stream diagnostics") {
                LabeledContent("Frames encoded", value: "\(stats.frames)")
                LabeledContent("RTP packets sent", value: "\(stats.packets)")
                LabeledContent("Dash decoded", value: "\(controller.dashDecoded)")
                Button("Project test pattern") { controller.project(.testPattern) }
                if controller.dashDecoded == 0 && stats.packets > 20 {
                    Label("Sending video but the dash hasn't acked a frame — check the log for the SPS line.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(DesignTokens.Typography.status).foregroundStyle(DesignTokens.Colour.warning)
                }
            }
            Section("Log") {
                if entries.isEmpty {
                    Text("No log entries yet.").foregroundStyle(.secondary)
                }
                ForEach(Array(entries.enumerated().reversed()), id: \.offset) { _, line in
                    Text(line).font(.system(.caption, design: .monospaced))
                }
            }
        }
        .navigationTitle("Logs")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: entries.joined(separator: "\n")) {
                    Label("Share log", systemImage: "square.and.arrow.up")
                }
                .disabled(entries.isEmpty)
            }
            ToolbarItem(placement: .destructiveAction) {
                Button("Clear", role: .destructive) { DiagnosticsLog.shared.clear(); entries = [] }
                    .disabled(entries.isEmpty)
            }
        }
        .onReceive(timer) { _ in
            entries = DiagnosticsLog.shared.entries
            stats = controller.currentStats()
        }
    }
}
