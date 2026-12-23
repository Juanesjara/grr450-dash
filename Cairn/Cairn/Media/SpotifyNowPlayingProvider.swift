import Foundation
import UIKit
import Security
import SpotifyiOS

/// Spotify playback via the official App Remote SDK: the Spotify app does the actual
/// playback; we subscribe to player state (track metadata) and send transport commands.
///
/// Requirements (Spotify developer docs):
/// - Spotify app installed & user logged in; music should be playing to connect
///   (otherwise iOS suspends the Spotify app and the connection fails).
/// - A Spotify app registered at developer.spotify.com/dashboard: put its Client ID in
///   Info.plist `SpotifyClientID`, and whitelist `guerrilladash://callback` as a Redirect URI.
/// - Premium is required to *play tracks on demand* by URI; read/skip/pause of current
///   playback works through the already-playing session (capabilities checked at runtime).
///
/// All SDK calls happen on the main thread, per Spotify's threading guidance.
final class SpotifyNowPlayingProvider: NSObject, ObservableObject, SPTAppRemoteDelegate,
                                         SPTAppRemotePlayerStateDelegate, SPTSessionManagerDelegate {
    @Published private(set) var track: NowPlayingTrack?
    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: TimeInterval = 0
    @Published private(set) var artwork: UIImage?
    @Published private(set) var isConnected = false
    @Published private(set) var statusMessage: String? {
        didSet { DiagnosticsLog.shared.log("music", "spotify: \(statusMessage ?? "-")") }
    }
    private var artworkURI: String?

    let isConfigured: Bool
    private var appRemote: SPTAppRemote?
    private var sessionManager: SPTSessionManager?

    override init() {
        let clientID = Bundle.main.object(forInfoDictionaryKey: "SpotifyClientID") as? String ?? ""
        let redirectString = Bundle.main.object(forInfoDictionaryKey: "SpotifyRedirectURL") as? String ?? "guerrilladash://callback"
        isConfigured = !clientID.isEmpty && redirectString.hasPrefix("guerrilladash://")
        super.init()
        // Sideloaders rewrite the bundle ID; this is the one to register in Spotify's dashboard.
        DiagnosticsLog.shared.log("music", "spotify configured=\(isConfigured) bundle=\(Bundle.main.bundleIdentifier ?? "?")")
        guard isConfigured, let redirectURL = URL(string: redirectString) else {
            statusMessage = "Spotify not configured (set SpotifyClientID in Info.plist)"
            return
        }
        let configuration = SPTConfiguration(clientID: clientID, redirectURL: redirectURL)
        let remote = SPTAppRemote(configuration: configuration, logLevel: .debug)
        remote.delegate = self
        appRemote = remote
        sessionManager = SPTSessionManager(configuration: configuration, delegate: self)
        if let saved = Self.loadSession() {
            sessionManager?.session = saved
            remote.connectionParameters.accessToken = saved.accessToken
            DiagnosticsLog.shared.log("music", "spotify session restored (expired=\(saved.isExpired))")
            resume()
        }
    }

    // ── Saved session ───────────────────────────────────────────────────────
    // Keychain, because the session holds a long-lived refresh token. It survives app updates.
    private static let keychainItem: [CFString: Any] = [kSecClass: kSecClassGenericPassword,
                                                        kSecAttrService: "spotify-session"]

    private static func loadSession() -> SPTSession? {
        var query = keychainItem
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: SPTSession.self, from: data)
    }

    /// New or renewed session: keep it for the next launch and connect with it.
    private func use(_ session: SPTSession) {
        appRemote?.connectionParameters.accessToken = session.accessToken
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: session, requiringSecureCoding: true) {
            var item = Self.keychainItem
            SecItemDelete(item as CFDictionary)
            item[kSecValueData] = data
            // After first unlock: renewals also happen with the phone locked.
            item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let status = SecItemAdd(item as CFDictionary, nil)
            DiagnosticsLog.shared.log("music", "spotify session saved (status=\(status))")
        }
        connect()
    }

    /// A saved sign-in: reconnecting needs no new permission.
    var hasSession: Bool { sessionManager?.session != nil }

    /// Connects with the session we have, renewing it first if it expired (they last about 1 h).
    func resume() {
        guard !isConnected else { return }
        if sessionManager?.session?.isExpired == true {
            statusMessage = "Renewing Spotify session…"
            sessionManager?.renewSession()
        } else {
            connect()
        }
    }

    // ── Auth ────────────────────────────────────────────────────────────────
    /// Starts the Spotify authorization flow (opens Spotify app / web login).
    /// Callback URL is routed back via `handleOpenURL(_:)` from the app's onOpenURL.
    func authorize() {
        guard isConfigured else { statusMessage = "Spotify not configured"; return }
        statusMessage = "Authorizing with Spotify…"
        sessionManager?.initiateSession(with: .appRemoteControl, options: .default, campaign: nil)
    }

    /// Spotify only accepts App Remote connections after an app wakes it through an app
    /// switch; after it restarts, connecting gets "Connection refused" even while it plays.
    /// This opens Spotify for a moment (no permission screen once authorized) and comes back.
    func wake() {
        guard isConfigured else { return }
        statusMessage = "Opening Spotify…"
        appRemote?.authorizeAndPlayURI("") { [weak self] opened in
            if !opened { DispatchQueue.main.async { self?.statusMessage = "Couldn't open Spotify" } }
        }
    }

    @discardableResult
    func handleOpenURL(_ url: URL) -> Bool {
        // Back from wake(): a short-lived token for App Remote.
        if let params = appRemote?.authorizationParameters(from: url) {
            if let token = params[SPTAppRemoteAccessTokenKey] {
                appRemote?.connectionParameters.accessToken = token
                connect()
                return true
            }
            if let error = params[SPTAppRemoteErrorDescriptionKey] {
                statusMessage = "Spotify: \(error)"
                return true
            }
        }
        guard let sessionManager else { return false }
        return sessionManager.application(UIApplication.shared, open: url, options: [:])
    }

    // SPTSessionManager calls back on a background thread. App Remote must be used from
    // the main thread: connect() from here hangs with neither success nor failure.
    func sessionManager(manager: SPTSessionManager, didFailWith error: Error) {
        DispatchQueue.main.async {
            self.statusMessage = "Spotify auth failed: \(error.localizedDescription)"
            self.scheduleReconnect(after: 60)   // e.g. a renewal without internet on the dash Wi-Fi
        }
    }

    func sessionManager(manager: SPTSessionManager, didRenew session: SPTSession) {
        DispatchQueue.main.async { self.use(session) }
    }

    func sessionManager(manager: SPTSessionManager, didInitiate session: SPTSession) {
        DispatchQueue.main.async {
            self.statusMessage = "Authorized — connecting…"
            self.use(session)
        }
    }

    // ── Connection ──────────────────────────────────────────────────────────
    func connect() {
        guard isConfigured, !isConnected else { return }
        appRemote?.connect()
    }

    /// iOS or Spotify drops the link now and then (e.g. Spotify suspended while paused).
    /// Retry every 5 s while we hold a token, so a ride doesn't need the phone.
    private var reconnectPending = false
    private func scheduleReconnect(after seconds: TimeInterval = 5) {
        guard !reconnectPending, appRemote?.connectionParameters.accessToken != nil else { return }
        reconnectPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.reconnectPending = false
            self?.resume()
        }
    }

    func disconnect() {
        appRemote?.disconnect()
        isConnected = false
    }

    func appRemoteDidEstablishConnection(_ appRemote: SPTAppRemote) {
        isConnected = true
        statusMessage = "Connected to Spotify"
        appRemote.playerAPI?.delegate = self
        appRemote.playerAPI?.subscribe(toPlayerState: { [weak self] _, error in
            if let error { self?.statusMessage = "Subscribe failed: \(error.localizedDescription)" }
        })
        refresh()
    }

    func appRemote(_ appRemote: SPTAppRemote, didFailConnectionAttemptWithError error: Error?) {
        isConnected = false
        statusMessage = "Spotify connect failed — play music in Spotify first, then retry"
        DiagnosticsLog.shared.log("music", "spotify connect error: \(String(describing: error))")
        scheduleReconnect()
    }

    func appRemote(_ appRemote: SPTAppRemote, didDisconnectWithError error: Error?) {
        isConnected = false
        // Keep the last song: iOS suspends Spotify ~30 s after a pause, and clearing it
        // would blank the dash music menu and cover until playback resumes.
        isPlaying = false
        statusMessage = "Disconnected from Spotify"
        DiagnosticsLog.shared.log("music", "spotify disconnect error: \(String(describing: error))")
        scheduleReconnect()
    }

    // ── Player state ────────────────────────────────────────────────────────
    func playerStateDidChange(_ playerState: SPTAppRemotePlayerState) {
        let t = playerState.track
        track = Self.makeTrack(title: t.name,
                               artists: [t.artist.name].compactMap { $0 },
                               album: t.album.name,
                               durationMs: Int(t.duration))
        isPlaying = !playerState.isPaused
        elapsed = TimeInterval(playerState.playbackPosition) / 1000.0
        let uri = t.uri
        if uri != artworkURI, let imageAPI = appRemote?.imageAPI {
            artworkURI = uri
            artwork = nil
            imageAPI.fetchImage(forItem: t, with: CGSize(width: 300, height: 300), callback: { [weak self] image, error in
                guard let self, self.artworkURI == uri else { return }   // song already changed
                self.artwork = image as? UIImage
                if self.artwork == nil {
                    self.artworkURI = nil   // retry on the next player state
                    DiagnosticsLog.shared.log("music", "artwork fetch failed: \(String(describing: error))")
                }
            })
        }
    }

    func refresh() {
        guard isConnected else { return }
        appRemote?.playerAPI?.getPlayerState { [weak self] result, _ in
            if let state = result as? SPTAppRemotePlayerState { self?.playerStateDidChange(state) }
        }
    }

    /// Pure mapping used by tests (SDK objects are awkward to fabricate).
    static func makeTrack(title: String, artists: [String], album: String, durationMs: Int) -> NowPlayingTrack {
        NowPlayingTrack(title: title,
                        album: album,
                        artist: artists.joined(separator: ", "),
                        duration: TimeInterval(durationMs) / 1000.0)
    }

    // ── Transport ───────────────────────────────────────────────────────────
    func togglePlayPause() {
        if isPlaying { appRemote?.playerAPI?.pause { _, _ in } }
        else { appRemote?.playerAPI?.resume { _, _ in } }
        refresh()
    }

    func nextTrack() { appRemote?.playerAPI?.skip(toNext: { _, _ in }); refresh() }
    func previousTrack() { appRemote?.playerAPI?.skip(toPrevious: { _, _ in }); refresh() }
}
