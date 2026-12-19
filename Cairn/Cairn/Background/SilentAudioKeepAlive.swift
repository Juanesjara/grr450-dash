import Foundation
import AVFoundation

/// Second background keep-alive besides location: loops a silent clip through
/// AVAudioPlayer with the `audio` background mode (already in Info.plist). While it
/// plays, iOS does not suspend the app, so DashSession heartbeats and RTP keep going
/// with the app in the background or the screen locked.
///
/// Uses `.playback` + `.mixWithOthers` so it never interrupts or takes over the
/// rider's music (Spotify / Apple Music keep playing and keep Now Playing).
final class SilentAudioKeepAlive {
    static let shared = SilentAudioKeepAlive()

    private var player: AVAudioPlayer?
    private(set) var isRunning = false
    private var observers: [NSObjectProtocol] = []

    private init() {}

    func start() {
        guard !isRunning else { return }
        isRunning = true
        restoreSession()
        do {
            let p = try AVAudioPlayer(data: Self.silentWav())
            p.numberOfLoops = -1
            p.volume = 0
            p.prepareToPlay()
            p.play()
            player = p
            DiagnosticsLog.shared.log("keepalive", "silent audio started (playing=\(p.isPlaying))")
        } catch {
            DiagnosticsLog.shared.log("keepalive", "silent audio failed: \(error)")
        }
        observe()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        player?.stop(); player = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        DiagnosticsLog.shared.log("keepalive", "silent audio stopped")
    }

    /// Back to the plain mixing session (e.g. after a voice prompt ducked others).
    func restoreSession() {
        let s = AVAudioSession.sharedInstance()
        do {
            try s.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try s.setActive(true)
        } catch {
            DiagnosticsLog.shared.log("keepalive", "audio session error: \(error)")
        }
    }

    private func observe() {
        guard observers.isEmpty else { return }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification,
                                        object: nil, queue: .main) { [weak self] note in
            guard let self, self.isRunning,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            DiagnosticsLog.shared.log("keepalive", "audio interruption \(type == .began ? "began" : "ended")")
            if type == .ended { self.resume() }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification,
                                        object: nil, queue: .main) { [weak self] _ in
            guard let self, self.isRunning else { return }
            DiagnosticsLog.shared.log("keepalive", "media services reset — restarting silent audio")
            self.isRunning = false
            self.player = nil
            self.start()
        })
    }

    private func resume() {
        restoreSession()
        if player?.isPlaying != true { player?.play() }
    }

    /// 1 s of 8 kHz 16-bit mono silence as an in-memory WAV.
    private static func silentWav() -> Data {
        let sampleRate: UInt32 = 8000
        let dataSize: UInt32 = sampleRate * 2
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append("RIFF".data(using: .ascii)!); u32(36 + dataSize)
        d.append("WAVE".data(using: .ascii)!)
        d.append("fmt ".data(using: .ascii)!); u32(16); u16(1); u16(1)
        u32(sampleRate); u32(sampleRate * 2); u16(2); u16(16)
        d.append("data".data(using: .ascii)!); u32(dataSize)
        d.append(Data(count: Int(dataSize)))
        return d
    }
}
