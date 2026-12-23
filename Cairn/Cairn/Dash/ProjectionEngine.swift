import Foundation
import CoreVideo
import UIKit

/// Ties the streaming pipeline together: off-screen render → VideoToolbox encode →
/// NAL processing → RTP → UDP, plus the dash keep-alives via `DashSession`. This is
/// what holds the dash connection open — without a video stream the dash drops the
/// session ("Timeout!") after a few seconds.
final class ProjectionEngine {
    enum Mode { case testPattern, wallpaper, music, navigation }

    private let session: DashSession
    private let encoder: DashEncoder
    private let nal: NalProcessor
    private let rtp: RtpPacketizer
    private let factory = PixelBufferFactory()
    private let idle = DashIdleRenderer()
    private let test = TestPatternRenderer()

    var mode: Mode = .testPattern
    var wallpaper: DashWallpaperInfo?
    var navRenderer: NavRenderer?

    private var loop: Task<Void, Never>?
    private let startMs = Int64(Date().timeIntervalSince1970 * 1000)

    private let statsLock = NSLock()
    private var framesEncoded = 0

    init(session: DashSession) {
        self.session = session
        let counter = Counter()
        self.counter = counter
        let rtp = RtpPacketizer { [weak session] pkt in
            if session?.sendRtp(pkt) == true { counter.bumpPackets() }
        }
        self.rtp = rtp
        let idrCache = IdrCache()
        self.idrCache = idrCache
        let nal = NalProcessor { data, endOfAU in
            // The `true` flag marks the SPS+PPS+IDR bundle: keep the latest one so it
            // can be replayed while the hardware encoder is unavailable (background).
            if endOfAU { idrCache.store(data) }
            rtp.packetize(nal: data, endOfAU: endOfAU,
                          wallClockMs: Int64(Date().timeIntervalSince1970 * 1000))
        }
        self.nal = nal
        self.encoder = DashEncoder { data, _ in nal.process(data) }
    }

    /// Thread-safe packet counter shared with the RTP sink closure.
    final class Counter {
        private let lock = NSLock()
        private var packets = 0
        func bumpPackets() { lock.lock(); packets += 1; lock.unlock() }
        var value: Int { lock.lock(); defer { lock.unlock() }; return packets }
    }
    private let counter: Counter

    /// Latest SPS+PPS+IDR bundle emitted by `NalProcessor` (thread-safe).
    /// Keeps the two most recent *distinct* bundles: replaying the very same IDR over
    /// and over repeats its idr_pic_id, which a decoder may treat as the same picture
    /// and never output. Alternating two IDRs (VideoToolbox varies idr_pic_id between
    /// them) makes each replay a new picture.
    final class IdrCache {
        private let lock = NSLock()
        private var last: Data?
        private var previous: Data?
        private var flip = false
        private var replaceAll = false
        func store(_ d: Data) {
            lock.lock()
            if replaceAll { previous = nil; last = d; replaceAll = false }
            else if d != last { previous = last; last = d }
            lock.unlock()
        }
        /// The picture changed: the next stored IDR evicts both old ones (which stay
        /// available until then, in case the encoder can't produce a new one).
        func replaceOnNextStore() { lock.lock(); replaceAll = true; lock.unlock() }
        var value: Data? { lock.lock(); defer { lock.unlock() }; return last }
        var hasPair: Bool { lock.lock(); defer { lock.unlock() }; return previous != nil }
        /// Next bundle to replay: alternates between the last two when both exist.
        func next() -> Data? {
            lock.lock(); defer { lock.unlock() }
            flip.toggle()
            if flip, let p = previous { return p }
            return last
        }
    }
    private let idrCache: IdrCache

    /// App lifecycle flags, written from main-thread notifications and read by `run()`.
    final class LifecycleState {
        private let lock = NSLock()
        private var _inBackground = false
        private var _needsReset = false
        var inBackground: Bool { lock.lock(); defer { lock.unlock() }; return _inBackground }
        func enterBackground() { lock.lock(); _inBackground = true; lock.unlock() }
        func enterForeground() {
            lock.lock()
            if _inBackground { _needsReset = true }
            _inBackground = false
            lock.unlock()
        }
        /// Returns true once after a background → foreground transition.
        func consumeNeedsReset() -> Bool {
            lock.lock(); defer { lock.unlock() }
            let r = _needsReset; _needsReset = false; return r
        }
    }
    private let lifecycle = LifecycleState()
    private var observers: [NSObjectProtocol] = []

    func stats() -> (frames: Int, packets: Int) {
        statsLock.lock(); let f = framesEncoded; statsLock.unlock()
        return (f, counter.value)
    }

    func setNowPlaying(_ track: NowPlayingTrack?, artwork: UIImage?) {
        idle.setNowPlaying(title: track?.title, artist: track?.artist ?? "", artwork: artwork)
    }

    func setLyrics(_ lyrics: Lyrics?, clock: PlaybackClock) { idle.setLyrics(lyrics, clock: clock) }

    func start() {
        observeLifecycle()
        encoder.prepare()
        session.startStreaming()
        loop = Task.detached { [weak self] in await self?.run() }
        DiagnosticsLog.shared.log("projection", "started (\(mode))")
    }

    func stop() {
        loop?.cancel(); loop = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        encoder.release()
        idle.release()
        DiagnosticsLog.shared.log("projection", "stopped")
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    private func observeLifecycle() {
        guard observers.isEmpty else { return }
        let nc = NotificationCenter.default
        let lc = lifecycle
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                        object: nil, queue: nil) { _ in
            lc.enterBackground()
            DiagnosticsLog.shared.log("lifecycle", "entered background — encoder paused, replaying cached IDR")
        })
        let fg: @Sendable (Notification) -> Void = { note in
            let wasBg = lc.inBackground
            lc.enterForeground()
            if wasBg {
                DiagnosticsLog.shared.log("lifecycle", "back to foreground (\(note.name.rawValue)) — encoder will reset")
            }
        }
        observers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                        object: nil, queue: nil, using: fg))
        observers.append(nc.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                        object: nil, queue: nil, using: fg))
        // If the engine starts while already in the background (e.g. auth completed
        // with the screen locked), begin in fallback mode.
        DispatchQueue.main.async {
            if UIApplication.shared.applicationState == .background { lc.enterBackground() }
        }
    }

    private func run() async {
        var tick = 0
        var lastResetMs: Int64 = 0
        var fallbackActive = false
        var idrReplays = 0
        var songRevision = idle.nowPlayingRevision
        var bgRefreshFrames = 0
        while !Task.isCancelled {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let pts = nowMs - startMs
            let bg = lifecycle.inBackground

            // Rebuild the encoder after returning to the foreground, or if it failed
            // while in the foreground (throttled to once per second).
            if !bg {
                let wantReset = lifecycle.consumeNeedsReset() || encoder.failed
                if wantReset && nowMs - lastResetMs >= 1000 {
                    lastResetMs = nowMs
                    let wasFailed = encoder.failed
                    encoder.reset()
                    DiagnosticsLog.shared.log("encoder",
                        "reset (wasFailed=\(wasFailed)) — next frame forced IDR")
                }
            }

            // Song changed while in the background: try to encode the new picture once
            // (two IDRs, so replay can alternate them). If iOS refuses the encoder, the
            // old cached IDR keeps playing.
            let revision = idle.nowPlayingRevision
            if revision != songRevision {
                songRevision = revision
                if bg, mode == .music {
                    encoder.reset()
                    idrCache.replaceOnNextStore()
                    bgRefreshFrames = 2
                }
            }
            let refreshing = bg && bgRefreshFrames > 0
            if refreshing {
                if let buffer = factory.draw({ _ in self.idle.drawMusic() }) {
                    encoder.encode(pixelBuffer: buffer, ptsMs: pts, keyframe: true)
                }
                bgRefreshFrames -= 1
                if bgRefreshFrames == 0 {
                    DiagnosticsLog.shared.log("encoder", "background song refresh done (failed=\(encoder.failed))")
                }
            }

            if bg || encoder.failed {
                // No hardware encoder available: keep the dash fed with the last IDR
                // (≈2 fps). For a static wallpaper this keeps the image on screen.
                if !fallbackActive {
                    fallbackActive = true
                    idrReplays = 0
                    DiagnosticsLog.shared.log("projection",
                        "fallback: replaying cached IDR (bg=\(bg) failed=\(encoder.failed) cached=\(idrCache.value != nil) pair=\(idrCache.hasPair))")
                }
                // Skipped while refreshing: the encoder callback is feeding the packetizer.
                if tick % 2 == 0, !refreshing, let idr = idrCache.next() {
                    rtp.packetize(nal: idr, endOfAU: true, wallClockMs: nowMs)
                    idrReplays += 1
                    if idrReplays % 20 == 0 {   // ~10 s
                        DiagnosticsLog.shared.log("projection", "cached IDR replayed \(idrReplays)x")
                    }
                }
            } else {
                if fallbackActive {
                    fallbackActive = false
                    DiagnosticsLog.shared.log("projection",
                        "fallback ended after \(idrReplays) IDR replays — encoding live")
                }
                let buffer = factory.draw { ctx in
                    switch self.mode {
                    case .testPattern: self.test.draw(into: ctx, ptsMs: pts)
                    case .wallpaper: self.idle.draw(into: ctx, info: self.wallpaper)
                    case .music: self.idle.drawMusic()
                    case .navigation: self.navRenderer?.draw(into: ctx, ptsMs: pts)
                    }
                }
                if let buffer {
                    encoder.encode(pixelBuffer: buffer, ptsMs: pts)
                    statsLock.lock(); framesEncoded += 1; statsLock.unlock()
                }
            }
            tick += 1
            if tick % 8 == 0 {   // ~2 s
                let s = stats()
                DiagnosticsLog.shared.log("projection",
                    "frames=\(s.frames) rtp=\(s.packets) dashDecoded=\(session.dashDecodedFrames) bg=\(bg) state=\(session.state.rawValue) rxAge=\(session.rxAgeSeconds)s")
            }
            try? await Task.sleep(nanoseconds: 250_000_000)   // 4 fps
        }
    }
}
