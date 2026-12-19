import Foundation
import Combine
import UIKit
import AVFoundation

/// Which player is currently driving the dash media card / sheet.
enum MusicSource: String {
    case spotify = "Spotify"
    case appleMusic = "Apple Music"
    case none = "Nothing"
}

/// Merges the Spotify App Remote provider and the Apple system-music provider into
/// one interface for the dash + sheet. Spotify wins when it has a track (that's the
/// playback the rider started); otherwise Apple Music. Volume is always the system
/// output volume — Spotify has no volume API, the Music system player is our lever
/// for the `MPVolumeView` slider trick in `NowPlayingProvider`.
final class MusicNowPlayingController: ObservableObject {
    let spotify = SpotifyNowPlayingProvider()
    let apple = NowPlayingProvider()

    @Published private(set) var track: NowPlayingTrack?
    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var artwork: UIImage?
    @Published private(set) var source: MusicSource = .none
    @Published var volume: Float = AVAudioSession.sharedInstance().outputVolume {
        didSet { apple.volume = volume }
    }

    /// Side in px of the cover sent to the dash's music menu. 75 is the known-good size; the dash
    /// seems to draw it 1:1, so bigger ones are there to try on the bike.
    static let dashCoverSides = [75, 90, 105, 120, 140, 160]
    @Published var dashCoverSide = UserDefaults.standard.object(forKey: "dashCoverSide") as? Int ?? 75 {
        didSet { UserDefaults.standard.set(dashCoverSide, forKey: "dashCoverSide") }
    }

    private var cancellables = Set<AnyCancellable>()

    init() {
        // objectWillChange fires *before* the value changes: hop to the next main-queue
        // pass so recompute() reads the new track/artwork, not the previous ones.
        apple.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.recompute() }.store(in: &cancellables)
        spotify.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.recompute() }.store(in: &cancellables)
        recompute()
    }

    /// Source preference, pure for testing: Spotify track beats Apple track.
    static func activeSource(spotify: NowPlayingTrack?, apple: NowPlayingTrack?) -> MusicSource {
        if spotify != nil { return .spotify }
        if apple != nil { return .appleMusic }
        return .none
    }

    private func recompute() {
        source = Self.activeSource(spotify: spotify.track, apple: apple.track)
        switch source {
        case .spotify:
            track = spotify.track; isPlaying = spotify.isPlaying
            elapsed = spotify.elapsed; artwork = spotify.artwork
        case .appleMusic:
            track = apple.track; isPlaying = apple.isPlaying
            elapsed = apple.elapsed; artwork = apple.artwork
        case .none:
            track = nil; isPlaying = false; elapsed = 0; artwork = nil
        }
        if abs(volume - apple.volume) > 0.001 { volume = apple.volume }
    }

    func refresh() {
        apple.refresh()
        spotify.refresh()
        recompute()
    }

    // ── Spotify auth/connect (sheet buttons) ────────────────────────────────
    var spotifyConfigured: Bool { spotify.isConfigured }
    var spotifyStatus: String? { spotify.statusMessage }
    func authorizeSpotify() { spotify.authorize() }
    func connectSpotify() { spotify.connect() }
    @discardableResult
    func handleOpenURL(_ url: URL) -> Bool { spotify.handleOpenURL(url) }

    // ── Transport: routed to the active source; volume is always system volume ──
    // With no known source (e.g. Spotify playing but App Remote not connected) do
    // nothing: falling back to the system Music player would stop Spotify, start
    // Apple Music and pull the user out of the sheet.
    func togglePlayPause() {
        switch source {
        case .spotify: spotify.togglePlayPause()
        case .appleMusic: apple.togglePlayPause()
        case .none: DiagnosticsLog.shared.log("music", "play/pause ignored — no connected source")
        }
    }
    func nextTrack() {
        switch source {
        case .spotify: spotify.nextTrack()
        case .appleMusic: apple.nextTrack()
        case .none: DiagnosticsLog.shared.log("music", "next ignored — no connected source")
        }
    }
    func previousTrack() {
        switch source {
        case .spotify: spotify.previousTrack()
        case .appleMusic: apple.previousTrack()
        case .none: DiagnosticsLog.shared.log("music", "previous ignored — no connected source")
        }
    }

    func adjustVolume(by delta: Float) {
        let before = AVAudioSession.sharedInstance().outputVolume   // the phone's buttons change it too
        volume = min(1, max(0, before + delta))   // didSet -> apple.volume -> MPVolumeView slider
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            DiagnosticsLog.shared.log("music", "volume \(before) → \(AVAudioSession.sharedInstance().outputVolume)")
        }
    }

    @discardableResult
    func apply(_ command: MediaCommand) -> Bool {
        switch command {
        case .togglePlayPause: togglePlayPause()
        case .nextTrack: nextTrack()
        case .previousTrack: previousTrack()
        case .volumeUp: adjustVolume(by: 0.1)
        case .volumeDown: adjustVolume(by: -0.1)
        }
        return true
    }
}
