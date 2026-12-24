import Foundation
import CoreGraphics
import ImageIO
import AVFoundation
import UIKit

/// Draws the active idle wallpaper into the dash frame — Swift port of OpenDash's
/// `DashIdleRenderer`. Image / GIF / video, with the video frame-decode capped at
/// 8 fps to protect the screen-off thermal budget.
final class DashIdleRenderer {
    static let maxVideoFps: Double = 8
    private static let minVideoFrameInterval = 1.0 / maxVideoFps

    private var cachedPath: String?
    private var cachedKind: DashWallpaperKind?
    private var cachedImage: CGImage?
    private var gifSource: CGImageSource?
    private var gifFrameCount = 0
    private var gifDuration: Double = 0
    private var videoGenerator: AVAssetImageGenerator?
    private var videoDuration: Double = 0
    private var lastVideoDecode: Double = 0

    // Music screen: set from the main thread, drawn from the projection loop.
    private struct NowPlaying { let title: String, artist: String, artwork: UIImage?, backdrop: UIImage?, blur: UIImage? }
    private let npLock = NSLock()
    private var nowPlaying: NowPlaying?
    private var npRevision = 0
    private var lyrics: Lyrics?
    private var clock = PlaybackClock()

    /// Phone setting: the music screen shows the lyrics instead of the cover (when the song has them).
    static let lyricsKey = "dashMusicLyrics"
    private static var showsLyrics: Bool { UserDefaults.standard.bool(forKey: lyricsKey) }

    /// Seconds the lyrics run ahead of the song, to make up for the trip to the dash
    /// (4 fps loop + encoder + Wi-Fi + dash decoder). Tuned by ear from Now Playing.
    static let lyricsLeadKey = "dashLyricsLead"
    static let defaultLyricsLead = 0.5
    private static var lyricsLead: Double {
        UserDefaults.standard.object(forKey: lyricsLeadKey) as? Double ?? defaultLyricsLead
    }

    /// Changes when the picture does: song, presence of its cover, or the lyric line.
    var nowPlayingRevision: Int {
        npLock.lock(); defer { npLock.unlock() }
        guard Self.showsLyrics, let lyrics else { return npRevision }
        return npRevision &* 10_000 &+ (lyrics.index(at: clock.position() + Self.lyricsLead) ?? -1) &+ 2
    }

    func setLyrics(_ lyrics: Lyrics?, clock: PlaybackClock) {
        npLock.lock(); defer { npLock.unlock() }
        self.lyrics = lyrics
        self.clock = clock
    }

    func setNowPlaying(title: String?, artist: String, artwork: UIImage?) {
        npLock.lock(); defer { npLock.unlock() }
        // Composed once per cover, not on every frame.
        let same = artwork === nowPlaying?.artwork
        let backdrop = same ? nowPlaying?.backdrop : artwork.map(Self.makeBackdrop)
        let blur = same ? nowPlaying?.blur : artwork.map(Self.makeBlur)
        let new = title.map { NowPlaying(title: $0, artist: artist, artwork: artwork, backdrop: backdrop, blur: blur) }
        if new?.title != nowPlaying?.title || new?.artist != nowPlaying?.artist
            || (new?.artwork == nil) != (nowPlaying?.artwork == nil) { npRevision += 1 }
        nowPlaying = new
    }

    func draw(into ctx: CGContext, info: DashWallpaperInfo?) {
        // UIKit drawing (the context is flipped + pushed by PixelBufferFactory).
        UIColor(white: 0.05, alpha: 1).setFill()
        UIRectFill(CGRect(origin: .zero, size: DashFrame.size))
        guard let info else { return }
        switch info.kind {
        case .image: drawImage(ctx, info)
        case .gif: drawGif(ctx, info)
        case .video: drawVideo(ctx, info)
        }
    }

    /// Height of the black strip with the title, under the cover.
    private static let stripHeight: CGFloat = 58

    /// Music screen: the whole cover over a blurred copy of itself, title and artist in a black strip.
    func drawMusic() {
        UIColor.black.setFill()
        UIRectFill(CGRect(origin: .zero, size: DashFrame.size))
        npLock.lock()
        let np = nowPlaying ?? NowPlaying(title: "No music playing", artist: "", artwork: nil, backdrop: nil, blur: nil)
        let lyrics = Self.showsLyrics ? self.lyrics : nil
        let position = clock.position() + Self.lyricsLead
        npLock.unlock()
        let stripY = DashFrame.size.height - Self.stripHeight
        if let lyrics {
            np.blur?.draw(at: .zero)
            UIColor.black.setFill()
            UIRectFill(CGRect(x: 0, y: stripY, width: DashFrame.size.width, height: Self.stripHeight))
            let i = lyrics.index(at: position)
            func line(_ k: Int) -> String { lyrics.lines.indices.contains(k) ? lyrics.lines[k].text : "" }
            let dim = UIColor(white: 1, alpha: 0.5)
            drawBlock(i.map { line($0 - 1) } ?? "", centerY: 24, maxHeight: 42, width: 426, size: 17, minSize: 13, color: dim)
            drawBlock(i.map(line).flatMap { $0.isEmpty ? nil : $0 } ?? "♪", centerY: 121, maxHeight: 146, width: 466,
                      size: 28, minSize: 18, color: .white)
            drawBlock(line((i ?? -1) + 1), centerY: 218, maxHeight: 42, width: 426, size: 17, minSize: 13, color: dim)
        } else {
            np.backdrop?.draw(at: .zero)
        }
        let textY = np.backdrop == nil && lyrics == nil ? 115 : stripY + 5
        drawCentered(np.title, y: textY, size: 24, color: .white)
        drawCentered(np.artist, y: textY + 29, size: 16, color: .lightGray)
    }

    /// Wrapped text centered on `centerY`, shrunk until all of it fits in `maxHeight`.
    private func drawBlock(_ text: String, centerY: CGFloat, maxHeight: CGFloat, width: CGFloat,
                           size: CGFloat, minSize: CGFloat, color: UIColor) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        let fit = Self.fit(text, width: width, maxHeight: maxHeight, size: size, minSize: minSize)
        let height = min(fit.height, maxHeight)
        (text as NSString).draw(with: CGRect(x: (DashFrame.size.width - width) / 2, y: centerY - height / 2,
                                             width: width, height: height),
                                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                attributes: [.font: fit.font, .foregroundColor: color, .paragraphStyle: style],
                                context: nil)
    }

    /// Largest bold font from `size` down to `minSize` whose wrapped text fits, and the height it takes.
    static func fit(_ text: String, width: CGFloat, maxHeight: CGFloat,
                    size: CGFloat, minSize: CGFloat) -> (font: UIFont, height: CGFloat) {
        var size = size
        while true {
            let font = UIFont.systemFont(ofSize: size, weight: .bold)
            let box = (text as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                      options: .usesLineFragmentOrigin,
                                                      attributes: [.font: font], context: nil)
            if box.height <= maxHeight || size <= minSize { return (font, ceil(box.height)) }
            size -= 1
        }
    }

    /// Lyrics background: the cover blurred over the whole screen, darkened so the words read.
    private static func makeBlur(_ cover: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let tinySize = CGSize(width: 12, height: 12)
        let tiny = UIGraphicsImageRenderer(size: tinySize, format: format).image { _ in
            cover.draw(in: CGRect(origin: .zero, size: tinySize))
        }
        let size = DashFrame.size
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            ctx.cgContext.interpolationQuality = .high
            tiny.draw(in: CGRect(x: -20, y: (size.height - size.width) / 2 - 20,
                                 width: size.width + 40, height: size.width + 40))
            UIColor(white: 0, alpha: 0.6).setFill()
            ctx.fill(CGRect(origin: .zero, size: size), blendMode: .normal)
        }
    }

    private static func makeBackdrop(_ cover: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        // Blur by shrinking and stretching: plain CPU drawing, because songs also change
        // with the phone locked, where iOS refuses GPU work (Core Image).
        let tinySize = CGSize(width: 12, height: 12)
        let tiny = UIGraphicsImageRenderer(size: tinySize, format: format).image { _ in
            cover.draw(in: CGRect(origin: .zero, size: tinySize))
        }
        let size = CGSize(width: DashFrame.size.width, height: DashFrame.size.height - stripHeight)
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            ctx.cgContext.interpolationQuality = .high
            tiny.draw(in: CGRect(x: -20, y: (size.height - size.width) / 2 - 20,
                                 width: size.width + 40, height: size.width + 40))
            UIColor(white: 0, alpha: 0.45).setFill()
            ctx.fill(CGRect(origin: .zero, size: size), blendMode: .normal)
            cover.draw(in: CGRect(x: (size.width - size.height) / 2, y: 0, width: size.height, height: size.height))
        }
    }

    private func drawCentered(_ text: String, y: CGFloat, size: CGFloat, color: UIColor) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(in: CGRect(x: 50, y: y, width: DashFrame.size.width - 100, height: size + 8),
                                withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .semibold),
                                                 .foregroundColor: color, .paragraphStyle: style])
    }

    func release() {
        cachedImage = nil; gifSource = nil; videoGenerator = nil
        cachedPath = nil; cachedKind = nil
    }

    // ── Image (pre-rendered 526×300 PNG) ─────────────────────────────────────
    private func drawImage(_ ctx: CGContext, _ info: DashWallpaperInfo) {
        if cachedPath != info.path || cachedKind != .image {
            cachedImage = UIImage(contentsOfFile: info.path)?.cgImage
            cachedPath = info.path; cachedKind = .image
        }
        if let img = cachedImage {
            UIImage(cgImage: img).draw(in: CGRect(origin: .zero, size: DashFrame.size))
        }
    }

    // ── GIF (animated via ImageIO) ───────────────────────────────────────────
    private func drawGif(_ ctx: CGContext, _ info: DashWallpaperInfo) {
        if cachedPath != info.path || cachedKind != .gif {
            gifSource = CGImageSourceCreateWithURL(URL(fileURLWithPath: info.path) as CFURL, nil)
            gifFrameCount = gifSource.map { CGImageSourceGetCount($0) } ?? 0
            gifDuration = max(0.1, Double(gifFrameCount) * 0.1)
            cachedPath = info.path; cachedKind = .gif
        }
        guard let src = gifSource, gifFrameCount > 0 else { return }
        let t = Date().timeIntervalSince1970.truncatingRemainder(dividingBy: gifDuration) / gifDuration
        let index = min(gifFrameCount - 1, Int(t * Double(gifFrameCount)))
        if let frame = CGImageSourceCreateImageAtIndex(src, index, nil) {
            drawScaled(frame, ctx, info)
        }
    }

    // ── Video (frame-at-time via AVAssetImageGenerator, capped 8 fps) ─────────
    private func drawVideo(_ ctx: CGContext, _ info: DashWallpaperInfo) {
        if cachedPath != info.path || cachedKind != .video {
            let asset = AVURLAsset(url: URL(fileURLWithPath: info.path))
            let gen = AVAssetImageGenerator(asset: asset)
            gen.requestedTimeToleranceBefore = .zero
            gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 8)
            gen.maximumSize = DashFrame.size
            videoGenerator = gen
            videoDuration = max(1.0, CMTimeGetSeconds(asset.duration))
            cachedPath = info.path; cachedKind = .video
            cachedImage = nil
        }
        let now = ProcessInfo.processInfo.systemUptime
        if cachedImage == nil || now - lastVideoDecode >= Self.minVideoFrameInterval {
            lastVideoDecode = now
            let t = Date().timeIntervalSince1970.truncatingRemainder(dividingBy: videoDuration)
            if let gen = videoGenerator,
               let frame = try? gen.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) {
                cachedImage = frame
            }
        }
        if let img = cachedImage { drawScaled(img, ctx, info) }
    }

    private func drawScaled(_ image: CGImage, _ ctx: CGContext, _ info: DashWallpaperInfo) {
        let rect = WallpaperLayout.rect(srcW: CGFloat(image.width), srcH: CGFloat(image.height),
                                        dst: DashFrame.size, fit: info.fit,
                                        h: info.horizontalBias, v: info.verticalBias)
        UIImage(cgImage: image).draw(in: rect)
    }
}
