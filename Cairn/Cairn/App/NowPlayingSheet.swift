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

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                artwork
                if let track = provider.track {
                    VStack(spacing: 4) {
                        Text(track.title).font(.title3).fontWeight(.semibold)
                            .multilineTextAlignment(.center).lineLimit(2)
                        Text(track.artist).font(.subheadline).foregroundStyle(.secondary)
                        if !track.album.isEmpty {
                            Text(track.album).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    progress(elapsed: provider.elapsed, duration: track.duration)
                    controls
                    volume
                } else {
                    Text("Nothing playing")
                        .font(.headline)
                    Text("Play music in Spotify or Apple Music and it will appear here and on the dash. "
                         + "YouTube Music has no public API for other apps, so it can't be shown or controlled from here.")
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                spotifySection
                Spacer()
            }
            .padding()
            .background(HiddenVolumeView().frame(width: 1, height: 1).opacity(0.01))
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

    @ViewBuilder private var spotifySection: some View {
        VStack(spacing: 8) {
            Text("Source: \(provider.source.rawValue)").font(.caption).foregroundStyle(.secondary)
            if provider.spotifyConfigured {
                if provider.spotify.isConnected {
                    Text("Spotify connected").font(.caption).foregroundStyle(.green)
                } else {
                    Button("Connect Spotify") { provider.authorizeSpotify() }
                    Text("Play music in Spotify first, then connect. "
                         + "Requires the Spotify app and a registered Client ID.")
                        .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                if let status = provider.spotifyStatus {
                    Text(status).font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("Spotify SDK not configured — set SpotifyClientID in Info.plist "
                     + "(register the app at developer.spotify.com, redirect URI guerrilladash://callback).")
                    .font(.caption2).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
        }
    }

    @ViewBuilder private var artwork: some View {
        if let image = provider.artwork {
            Image(uiImage: image).resizable().scaledToFit()
                .frame(width: 200, height: 200).clipShape(RoundedRectangle(cornerRadius: 12))
        } else {
            Image(systemName: "music.note.list").font(.system(size: 72))
                .foregroundStyle(.secondary).frame(width: 200, height: 200)
        }
    }

    private func progress(elapsed: TimeInterval, duration: TimeInterval) -> some View {
        VStack(spacing: 4) {
            ProgressView(value: duration > 0 ? elapsed / duration : 0)
            HStack {
                Text(timeString(elapsed)); Spacer(); Text(timeString(duration))
            }.font(.caption).foregroundStyle(.secondary)
        }
    }

    private var controls: some View {
        HStack(spacing: 36) {
            Button { provider.previousTrack() } label: {
                Image(systemName: "backward.fill").font(.title)
            }
            Button { provider.togglePlayPause() } label: {
                Image(systemName: provider.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 52))
            }
            Button { provider.nextTrack() } label: {
                Image(systemName: "forward.fill").font(.title)
            }
        }
        .buttonStyle(.plain)
    }

    private var volume: some View {
        HStack {
            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
            Slider(value: $provider.volume, in: 0...1)
            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
        }
        .accessibilityLabel("Volume")
    }

    private func timeString(_ t: TimeInterval) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
