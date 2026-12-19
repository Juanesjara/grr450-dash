import Foundation
import AVFoundation
import AudioToolbox

/// On-device turn-by-turn voice — mirrors the Kotlin `VoiceManager`: off / chime /
/// full. Ducks other audio so guidance is audible over music.
final class VoiceManager: NSObject, AVSpeechSynthesizerDelegate {
    enum Mode: String, CaseIterable { case off, chime, full }
    var mode: Mode = .full

    private let synth = AVSpeechSynthesizer()

    override init() {
        super.init()
        synth.delegate = self
    }

    func announce(_ text: String) {
        switch mode {
        case .off: return
        case .chime:
            configureAudio()
            AudioServicesPlaySystemSound(1057)   // short alert tone
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.releaseDucking() }
        case .full:
            configureAudio()
            let u = AVSpeechUtterance(string: text)
            u.rate = AVSpeechUtteranceDefaultSpeechRate
            synth.speak(u)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        releaseDucking()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        releaseDucking()
    }

    /// Un-duck the rider's music once the prompt is over. If the silent-audio
    /// keep-alive is running, go back to its plain mixing session; otherwise
    /// deactivate so other audio returns to full volume.
    private func releaseDucking() {
        guard !synth.isSpeaking else { return }
        if SilentAudioKeepAlive.shared.isRunning {
            SilentAudioKeepAlive.shared.restoreSession()
        } else {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func configureAudio() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: [.duckOthers, .mixWithOthers])
        try? session.setActive(true)
    }
}
