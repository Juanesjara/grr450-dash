import Foundation
import Combine
import CoreLocation
import UIKit

/// App-level orchestrator shared across screens: owns the dash session, projection
/// engine, navigation engine, GPS, voice, and call observer, and wires them together.
final class DashController: ObservableObject {
    let session = DashSession(controlMode: .both)
    let nav = NavEngine()
    let location = LocationProvider()
    let voice = VoiceManager()
    let nowPlaying = MusicNowPlayingController()

    private let callObserver = CallObserver()
    private let navRenderer = NavRenderer()
    private let basemap = BasemapProvider()
    private var engine: ProjectionEngine?
    /// Where rides are saved (set by the app at launch).
    weak var data: AppData?
    private var rideFix: CLLocation?
    private var rideKm = 0.0

    /// Connection errors only (shown on the Dash tab). Navigation/GPS errors
    /// go to `navError` so they surface on the Navigate tab instead (audit P0-2).
    @Published var lastError: String?
    @Published var navError: String?
    @Published var stats: (frames: Int, packets: Int) = (0, 0)

    private var cancellables = Set<AnyCancellable>()
    private var destination: CLLocationCoordinate2D?
    private var destinationName = "juanesjarar"

    var connState: DashState { session.state }
    var dashDecoded: Int { session.dashDecodedFrames }

    init() {
        navRenderer.basemap = basemap

        // Forward nested ObservableObject changes so views observing the controller refresh.
        session.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)
        nav.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &cancellables)

        session.onError = { [weak self] in self?.lastError = $0 }
        session.onButton = { [weak self] in self?.handleButton($0) }
        callObserver.onCall = { [weak self] in self?.session.updateCall(callerName: $0) }

        // Song + cover -> the dash's own music menu (sent by the session's 1 Hz loop).
        let cover = nowPlaying.$artwork.removeDuplicates { $0 === $1 }.map(Self.coverPackets)
        nowPlaying.$track.combineLatest(nowPlaying.$isPlaying, cover).sink { [weak self] track, playing, cover in
            let card = track.flatMap { t in
                t.title.isEmpty ? nil : DashSession.MusicCard(title: t.title, album: t.album, artist: t.artist,
                                                              playing: playing, cover: cover)
            }
            self?.session.updateNowPlaying(card)
        }.store(in: &cancellables)

        // Cover + title on the dash music screen.
        nowPlaying.$track.combineLatest(nowPlaying.$artwork).sink { [weak self] track, artwork in
            self?.engine?.setNowPlaying(track, artwork: artwork)
        }.store(in: &cancellables)
        nowPlaying.$lyrics.combineLatest(nowPlaying.$clock).sink { [weak self] lyrics, clock in
            self?.engine?.setLyrics(lyrics, clock: clock)
        }.store(in: &cancellables)

        // Auto-start projection the moment auth succeeds (avoids the dash decoder watchdog).
        // receive(on:) because $state fires before the value is set, and startStreaming()
        // checks session.state — without it the 4 Hz keep-alives never started.
        session.$state.receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self, state == .ready else { return }
            if self.engine == nil {
                self.project(self.nav.isNavigating ? .navigation
                             : self.nowPlaying.track != nil ? .music : .testPattern)
            } else {
                self.session.startStreaming()   // reconnected after an error
            }
        }.store(in: &cancellables)

        // GPS → nav engine → dash nav-info + renderer.
        location.onUpdate = { [weak self] loc in
            guard let self else { return }
            self.trackRide(loc)
            self.nav.update(location: loc)
            self.navRenderer.update(
                coords: self.nav.routeCoordinates,
                center: loc.coordinate,
                course: loc.course,
                instruction: self.nav.instruction,
                distanceToTurnM: self.nav.distanceToTurnM,
                eta: self.nav.etaHHMM)
            if self.nav.isNavigating {
                self.basemap.request(center: loc.coordinate, zoomMeters: self.navRenderer.zoom, heading: loc.course)
            }
        }
        nav.onNavInfo = { [weak self] mv, pd, pu, td, tu, eta in
            self?.session.updateNavInfo(maneuver: mv, primaryDist: pd, primaryUnit: pu,
                                        totalDist: td, totalUnit: tu, etaHHMM: eta)
        }
        nav.onSpeak = { [weak self] in self?.voice.announce($0) }
        nav.onReroute = { [weak self] from in self?.reroute(from: from) }
    }

    /// Rides log themselves: GPS distance while the dash is connected, saved every 100 m.
    /// Fixes under 5 km/h don't count, so GPS drift while parked adds nothing.
    private func trackRide(_ loc: CLLocation) {
        guard [.ready, .streaming].contains(session.state),
              loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 30 else { return }
        defer { rideFix = loc }
        guard let prev = rideFix, loc.timestamp.timeIntervalSince(prev.timestamp) < 30, loc.speed >= 1.4 else { return }
        rideKm += loc.distance(from: prev) / 1000
        if rideKm >= 0.1 {
            data?.logRide(addingKm: rideKm)
            rideKm = 0
        }
    }

    /// The dash's music menu only shows a 75x75 JPEG: bigger ones make the cover disappear
    /// (tried on our Guerrilla 450). The dash draws that screen, so its layout can't change.
    private static func coverPackets(_ image: UIImage?) -> [Data] {
        guard let image else { return [] }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let rect = CGRect(x: 0, y: 0, width: 75, height: 75)
        let jpeg = UIGraphicsImageRenderer(bounds: rect, format: format)
            .jpegData(withCompressionQuality: 0.5) { _ in image.draw(in: rect) }
        return DashCommands.albumArt(jpeg: jpeg)
    }

    // ── Connection ───────────────────────────────────────────────────────────
    func connect(ssid: String) {
        lastError = nil
        session.connect(ssid: ssid)
    }

    func disconnect() {
        engine?.stop(); engine = nil
        session.disconnect()
        // Location was only kept on to stay alive in the background while projecting.
        if !nav.isNavigating { location.stop() }
        SilentAudioKeepAlive.shared.stop()
    }

    func project(_ mode: ProjectionEngine.Mode) {
        let e = engine ?? ProjectionEngine(session: session)
        e.navRenderer = navRenderer
        e.mode = mode
        e.wallpaper = currentWallpaper
        e.setNowPlaying(nowPlaying.track, artwork: nowPlaying.artwork)
        e.setLyrics(nowPlaying.lyrics, clock: nowPlaying.clock)
        if engine == nil {
            e.start()
            startBackgroundKeepAlive()
        }
        engine = e
    }

    /// Background location keeps the process running (DashSession heartbeats + RTP)
    /// when the app is backgrounded or the screen locks, even in wallpaper mode.
    /// `NavEngine.update` is a no-op without a route, so fixes are harmless here.
    private func startBackgroundKeepAlive() {
        let start = { [weak self] in
            guard let self else { return }
            if self.location.authStatus == .notDetermined { self.location.requestAuthorization() }
            self.location.start()
            SilentAudioKeepAlive.shared.start()
            DiagnosticsLog.shared.log("projection", "background keep-alive (location + silent audio) on")
        }
        if Thread.isMainThread { start() } else { DispatchQueue.main.async(execute: start) }
    }

    /// Set by the view layer so projection can pick the active wallpaper.
    var currentWallpaper: DashWallpaperInfo?

    func currentStats() -> (frames: Int, packets: Int) { engine?.stats() ?? (0, 0) }

    // ── Navigation ─────────────────────────────────────────────────────────────
    func startNavigation(to dest: CLLocationCoordinate2D, name: String) {
        navError = nil
        destination = dest
        destinationName = name
        location.requestAuthorization()
        location.start()
        session.destinationName = name
        Task { await fetchAndStart(from: location.lastKnown?.coordinate, to: dest) }
    }

    func stopNavigation() {
        nav.stop()
        engine?.mode = .wallpaper
        // Keep location running while projecting (background keep-alive).
        if engine == nil { location.stop() }
    }

    private func reroute(from: CLLocationCoordinate2D) {
        guard let dest = destination else { return }
        Task { await fetchAndStart(from: from, to: dest) }
    }

    private func fetchAndStart(from: CLLocationCoordinate2D?, to: CLLocationCoordinate2D) async {
        guard let from else {
            await MainActor.run { self.navError = "Waiting for GPS fix…" }
            return
        }
        do {
            let route = try await OSRMRouter.route(from: from, to: to)
            await MainActor.run {
                self.nav.setRoute(route)
                self.session.updateRouteCard(name: self.destinationName)
                if self.engine != nil { self.engine?.mode = .navigation }
                else if self.session.state == .ready { self.project(.navigation) }
                DiagnosticsLog.shared.log("nav", "route: \(Int(route.totalDistanceM))m, \(route.steps.count) steps")
            }
        } catch {
            await MainActor.run { self.navError = "Routing failed: \(error)" }
        }
    }

    // ── Joystick (09 00) → left/right zoom the map while navigating, music otherwise. ──
    private func handleButton(_ code: UInt8) {
        DiagnosticsLog.shared.log("button", String(format: "code=0x%02X navigating=%@",
                                                   code, nav.isNavigating ? "yes" : "no"))
        if nav.isNavigating {
            switch code {
            case DashCommands.btnLeft: navRenderer.adjustZoom(0.8)    // zoom in
            case DashCommands.btnRight: navRenderer.adjustZoom(1.25)  // zoom out
            default:
                if let cmd = MediaCommandRouter.command(forButtonCode: code) {
                    nowPlaying.apply(cmd)
                }
            }
        } else if let cmd = MediaCommandRouter.command(forButtonCode: code) {
            nowPlaying.apply(cmd)
        }
    }
}
