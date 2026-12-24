import SwiftUI
import MediaPlayer

/// Keeps an `MPVolumeView` in the hierarchy so its slider exists for
/// `NowPlayingProvider.setSystemVolume` to drive programmatically.
struct HiddenVolumeView: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let v = MPVolumeView(frame: .zero)
        v.clipsToBounds = true
        return v
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

/// Phone-side Now Playing sheet: mirrors what the dash media card shows
/// (title/artist/album) and drives the same system player the dash joystick drives.
struct NowPlayingSheet: View {
    @ObservedObject var provider: MusicNowPlayingController
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DashIdleRenderer.lyricsKey) private var dashLyrics = false
    @AppStorage(DashIdleRenderer.lyricsLeadKey) private var lyricsLead = DashIdleRenderer.defaultLyricsLead

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    @ScaledMetric private var playGlyphSize: CGFloat = 52

    var body: some View {
        NavigationStack {
            ScrollView {
            VStack(spacing: DesignTokens.Spacing.section) {
                artwork
                if let track = provider.track {
                    VStack(spacing: 4) {
                        Text(track.title).font(DesignTokens.Typography.screenTitle)
                            .multilineTextAlignment(.center).lineLimit(2)
                        Text(track.artist).font(DesignTokens.Typography.secondary).foregroundStyle(.secondary)
                        if !track.album.isEmpty {
                            Text(track.album).font(DesignTokens.Typography.caption).foregroundStyle(.secondary)
                        }
                    }
                    progress(elapsed: provider.elapsed, duration: track.duration)
                    controls
                    volume
                } else {
                    Text("Nothing playing")
                        .font(DesignTokens.Typography.rowTitle)
                    Text("Play music in Spotify or Apple Music and it will appear here and on the dash. "
                         + "YouTube Music has no public API for other apps, so it can't be shown or controlled from here.")
                        .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                dashScreen
                spotifySection
            }
            .padding(DesignTokens.Spacing.screen)
            .frame(maxWidth: .infinity)
            }
            .navigationTitle("Now Playing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onReceive(timer) { _ in provider.refresh() }
            .onAppear { provider.refresh() }
        }
    }

    /// What the dash music screen shows; can be changed while riding.
    private var dashScreen: some View {
        VStack(spacing: DesignTokens.Spacing.tight) {
            Picker("Dash music screen", selection: $dashLyrics) {
                Text("Cover").tag(false)
                Text("Lyrics").tag(true)
            }
            .pickerStyle(.segmented)
            if dashLyrics {
                Stepper("Lyrics ahead: \(lyricsLead, specifier: "%.2f") s", value: $lyricsLead, in: -2...3, step: 0.25)
                Text("Late on the dash? Tap +. Early? Tap −.")
                    .font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
            }
            if dashLyrics, provider.track != nil, provider.lyrics == nil {
                Text("No synced lyrics for this song (yet): the dash shows the cover.")
                    .font(DesignTokens.Typography.helper).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
    }

    @ViewBuilder private var spotifySection: some View {
        VStack(spacing: DesignTokens.Spacing.tight) {
            Text("Source: \(provider.source.rawValue)").font(DesignTokens.Typography.caption).foregroundStyle(.secondary)
            if provider.spotifyConfigured {
                if provider.spotify.isConnected {
                    Label("Spotify connected", systemImage: "checkmark.circle.fill")
                        .font(DesignTokens.Typography.status).foregroundStyle(DesignTokens.Colour.success)
                } else if provider.spotify.hasSession {
                    // Disconnects are normal (Spotify sleeps after a pause): reuse the saved sign-in.
                    Button("Reconnect Spotify") { provider.reconnectSpotify() }
                        .buttonStyle(PrimaryButtonStyle())
                    Text("Opens Spotify for a second and comes back.")
                        .font(DesignTokens.Typography.helper).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Sign in to Spotify again") { provider.authorizeSpotify() }
                        .font(DesignTokens.Typography.helper)
                } else {
                    Button("Connect Spotify") { provider.authorizeSpotify() }
                        .buttonStyle(PrimaryButtonStyle())
                    Text("Play music in Spotify first, then connect. "
                         + "Requires the Spotify app and a registered Client ID.")
                        .font(DesignTokens.Typography.helper).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                if let status = provider.spotifyStatus {
                    Text(status).font(DesignTokens.Typography.helper).foregroundStyle(.secondary)
                }
            } else {
                Label("Spotify SDK not configured — set SpotifyClientID in Info.plist "
                      + "(register the app at developer.spotify.com, redirect URI guerrilladash://callback).",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(DesignTokens.Typography.status).foregroundStyle(DesignTokens.Colour.warning)
                    .multilineTextAlignment(.center)
            }
        }
    }

    @ViewBuilder private var artwork: some View {
        if let image = provider.artwork {
            Image(uiImage: image).resizable().scaledToFit()
                .frame(width: 200, height: 200)
                .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.artwork))
                .accessibilityHidden(true)
        } else {
            Image(systemName: "music.note.list").font(.largeTitle)
                .foregroundStyle(.secondary).frame(width: 200, height: 200)
                .accessibilityHidden(true)
        }
    }

    private func progress(elapsed: TimeInterval, duration: TimeInterval) -> some View {
        VStack(spacing: 4) {
            ProgressView(value: duration > 0 ? elapsed / duration : 0)
                .tint(DesignTokens.Colour.accent)
            HStack {
                Text(timeString(elapsed)); Spacer(); Text(timeString(duration))
            }.font(DesignTokens.Typography.caption).foregroundStyle(.secondary)
        }
    }

    private var controls: some View {
        HStack(spacing: DesignTokens.Spacing.section) {
            Button { provider.previousTrack() } label: {
                Image(systemName: "backward.fill").font(.title)
                    .frame(minWidth: DesignTokens.TouchTarget.transport,
                           minHeight: DesignTokens.TouchTarget.transport)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Previous track")

            Button { provider.togglePlayPause() } label: {
                Image(systemName: provider.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: playGlyphSize))
                    .frame(minWidth: DesignTokens.TouchTarget.transportPrimary,
                           minHeight: DesignTokens.TouchTarget.transportPrimary)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(provider.isPlaying ? "Pause" : "Play")
            .accessibilityValue(provider.isPlaying ? "Playing" : "Paused")

            Button { provider.nextTrack() } label: {
                Image(systemName: "forward.fill").font(.title)
                    .frame(minWidth: DesignTokens.TouchTarget.transport,
                           minHeight: DesignTokens.TouchTarget.transport)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Next track")
        }
        .buttonStyle(.plain)
        .tint(DesignTokens.Colour.accent)
    }

    private var volume: some View {
        HStack {
            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Slider(value: $provider.volume, in: 0...1)
                .tint(DesignTokens.Colour.accent)
                .accessibilityLabel("Volume")
            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }

    private func timeString(_ t: TimeInterval) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
