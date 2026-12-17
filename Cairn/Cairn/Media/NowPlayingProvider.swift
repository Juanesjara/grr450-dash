import Foundation
import MediaPlayer
import UIKit

/// Immutable snapshot of the system player's current item, safe to hand to the dash.
struct NowPlayingTrack: Equatable {
    var title: String
    var album: String
    var artist: String
    var duration: TimeInterval
}

/// Reads Apple Music / own-library playback via `systemMusicPlayer` and exposes it
/// for (a) the dash media card (05 0D) and (b) the phone-side Now Playing sheet,
/// plus transport + volume control back into the same player.
///
/// Scope limit (public iOS APIs): this sees the Music app only. Spotify and other
/// third-party players expose no public read/control API to other apps —
/// `MPNowPlayingInfoCenter` holds only our own app's info, and
/// `MPRemoteCommandCenter` only delivers commands to the current Now Playing app.
/// Their audio still reaches the helmet headset directly; we just can't show/control it.
final class NowPlayingProvider: ObservableObject {
    @Published private(set) var track: NowPlayingTrack?
    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: TimeInterval = 0
    /// System output volume. `MPMusicPlayerController.volume` is unavailable on iOS,
    /// so writes go through the system volume slider inside `MPVolumeView`.
    @Published var volume: Float = AVAudioSession.sharedInstance().outputVolume {
        didSet { Self.setSystemVolume(volume) }
    }
    @Published private(set) var artwork: UIImage?

    private let player = MPMusicPlayerController.systemMusicPlayer
    private var observers: [NSObjectProtocol] = []

    init() { start() }

    func start() {
        guard observers.isEmpty else { refresh(); return }
        player.beginGeneratingPlaybackNotifications()
        let center = NotificationCenter.default
        for name in [NSNotification.Name.MPMusicPlayerControllerNowPlayingItemDidChange,
                     NSNotification.Name.MPMusicPlayerControllerPlaybackStateDidChange,
                     NSNotification.Name.MPMusicPlayerControllerVolumeDidChange] {
            observers.append(center.addObserver(forName: name, object: player, queue: .main) { [weak self] _ in
                self?.refresh()
            })
        }
        refresh()
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        player.endGeneratingPlaybackNotifications()
    }

    /// Re-read item/state/position. Cheap; also called on a 1 s timer by the sheet.
    func refresh() {
        if let item = player.nowPlayingItem {
            track = NowPlayingTrack(title: item.title ?? "Unknown title",
                                    album: item.albumTitle ?? "",
                                    artist: item.artist ?? "",
                                    duration: item.playbackDuration)
            artwork = item.artwork?.image(at: CGSize(width: 300, height: 300))
        } else {
            track = nil
            artwork = nil
        }
        isPlaying = player.playbackState == .playing
        elapsed = player.currentPlaybackTime
        if abs(volume - AVAudioSession.sharedInstance().outputVolume) > 0.001 {
            volume = AVAudioSession.sharedInstance().outputVolume
        }
    }

    private static func setSystemVolume(_ value: Float) {
        func findVolumeSlider(in view: UIView) -> UISlider? {
            if let volumeView = view as? MPVolumeView {
                return volumeView.subviews.compactMap { $0 as? UISlider }.first
            }
            for sub in view.subviews { if let s = findVolumeSlider(in: sub) { return s } }
            return nil
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows {
                if let slider = findVolumeSlider(in: window) {
                    slider.value = value
                    return
                }
            }
        }
    }

    // ── Transport (drives the Music app via the system player) ──────────────
    func togglePlayPause() {
        if player.playbackState == .playing { player.pause() } else { player.play() }
        refresh()
    }

    func nextTrack() { player.skipToNextItem(); refresh() }
    func previousTrack() { player.skipToPreviousItem(); refresh() }

    func adjustVolume(by delta: Float) {
        volume = min(1, max(0, volume + delta))   // didSet pushes to player
    }

    /// Apply a routed dash-joystick media command. Returns true if consumed.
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
