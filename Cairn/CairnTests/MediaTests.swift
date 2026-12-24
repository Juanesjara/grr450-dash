import XCTest
import UIKit
import CoreVideo
@testable import Cairn

final class MediaCommandRouterTests: XCTestCase {
    func testCapturedJoystickCodesMapToTransport() {
        XCTAssertEqual(MediaCommandRouter.command(forButtonCode: 0x13), .nextTrack)        // RIGHT
        XCTAssertEqual(MediaCommandRouter.command(forButtonCode: 0x14), .previousTrack)    // LEFT
        XCTAssertEqual(MediaCommandRouter.command(forButtonCode: 0x15), .togglePlayPause)  // DOWN
    }

    func testDashMusicMenuCodes() {
        XCTAssertEqual(MediaCommandRouter.command(forButtonCode: 0x05), .togglePlayPause)
        XCTAssertEqual(MediaCommandRouter.command(forButtonCode: 0x06), .volumeUp)
        XCTAssertEqual(MediaCommandRouter.command(forButtonCode: 0x07), .volumeDown)
        XCTAssertEqual(MediaCommandRouter.command(forButtonCode: 0x09), .nextTrack)
        XCTAssertEqual(MediaCommandRouter.command(forButtonCode: 0x0A), .previousTrack)
        XCTAssertNil(MediaCommandRouter.command(forButtonCode: 0x0B))   // sent once on connect, not a button
    }

    func testUnknownCodesAreIgnored() {
        XCTAssertNil(MediaCommandRouter.command(forButtonCode: 0x00))
        XCTAssertNil(MediaCommandRouter.command(forButtonCode: 0xFF))
        XCTAssertNil(MediaCommandRouter.command(forButtonCode: 0x18))   // CLICK opens dash menus
    }
}

final class RideLogTests: XCTestCase {
    func testRideContinuesAfterShortDropAndSplitsAfterLongStop() {
        let t0 = Date()
        var rides: [Ride] = []
        AppData.logRide(&rides, addingKm: 0.1, at: t0)
        AppData.logRide(&rides, addingKm: 0.2, at: t0 + 300)           // 5 min later: same ride
        XCTAssertEqual(rides.count, 1)
        XCTAssertEqual(rides[0].distanceKm, 0.3, accuracy: 1e-9)
        XCTAssertEqual(rides[0].durationMin, 5, accuracy: 1e-9)
        AppData.logRide(&rides, addingKm: 0.1, at: t0 + 300 + 11 * 60) // 11 min stopped: new ride
        XCTAssertEqual(rides.count, 2)
    }
}

final class LyricsTests: XCTestCase {
    func testParsesTimedLinesAndFindsTheCurrentOne() {
        let lyrics = Lyrics.parse("[ar:Someone]\n[00:05.50] first\n[00:10.00][01:00.00] chorus\n[00:20.00]\n")
        XCTAssertEqual(lyrics?.lines.map(\.text), ["first", "chorus", "", "chorus"])
        XCTAssertNil(lyrics?.index(at: 2))
        XCTAssertEqual(lyrics?.index(at: 5.5), 0)
        XCTAssertEqual(lyrics?.index(at: 15), 1)
        XCTAssertEqual(lyrics?.index(at: 90), 3)
        XCTAssertNil(Lyrics.parse("no timestamps here"))
    }

    func testLongLinesShrinkUntilTheyFit() {
        func fit(_ text: String) -> (font: UIFont, height: CGFloat) {
            DashIdleRenderer.fit(text, width: 466, maxHeight: 146, size: 28, minSize: 18)
        }
        XCTAssertEqual(fit("short line").font.pointSize, 28)
        let long = fit(String(repeating: "palabras ", count: 22))   // ~200 characters
        XCTAssertLessThan(long.font.pointSize, 28)
        XCTAssertLessThanOrEqual(long.height, 146)
    }

    func testClockCountsOnOnlyWhilePlaying() {
        let start = Date()
        XCTAssertEqual(PlaybackClock(elapsed: 10, at: start, playing: true).position(start + 3), 13)
        XCTAssertEqual(PlaybackClock(elapsed: 10, at: start, playing: false).position(start + 3), 10)
    }
}

final class MusicSourcePreferenceTests: XCTestCase {
    private let apple = NowPlayingTrack(title: "A", album: "", artist: "", duration: 1)
    private let spotify = NowPlayingTrack(title: "S", album: "", artist: "", duration: 1)

    func testSpotifyWinsWhenPresent() {
        XCTAssertEqual(MusicNowPlayingController.activeSource(spotify: spotify, apple: apple), .spotify)
        XCTAssertEqual(MusicNowPlayingController.activeSource(spotify: spotify, apple: nil), .spotify)
    }

    func testFallsBackToAppleMusic() {
        XCTAssertEqual(MusicNowPlayingController.activeSource(spotify: nil, apple: apple), .appleMusic)
        XCTAssertEqual(MusicNowPlayingController.activeSource(spotify: nil, apple: nil), .none)
    }

    func testSpotifyTrackMapping() {
        let t = SpotifyNowPlayingProvider.makeTrack(title: "Song",
                                                    artists: ["A One", "B Two"],
                                                    album: "Album",
                                                    durationMs: 213_000)
        XCTAssertEqual(t.title, "Song")
        XCTAssertEqual(t.artist, "A One, B Two")
        XCTAssertEqual(t.album, "Album")
        XCTAssertEqual(t.duration, 213, accuracy: 0.001)
    }
}

final class MusicScreenTests: XCTestCase {
    func testCoverIsDrawnAndRevisionTracksSong() throws {
        let renderer = DashIdleRenderer()
        let red = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image {
            UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        }
        func coverPixelRed() throws -> UInt8 {
            let pb = try XCTUnwrap(PixelBufferFactory().draw { _ in renderer.drawMusic() })
            CVPixelBufferLockBaseAddress(pb, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
            let p = try XCTUnwrap(CVPixelBufferGetBaseAddress(pb)).assumingMemoryBound(to: UInt8.self)
            return p[110 * CVPixelBufferGetBytesPerRow(pb) + (DashFrame.width / 2) * 4 + 2]   // BGRA
        }
        XCTAssertLessThan(try coverPixelRed(), 50)
        renderer.setNowPlaying(title: "Song", artist: "A", artwork: red)
        XCTAssertGreaterThan(try coverPixelRed(), 200)
        let rev = renderer.nowPlayingRevision
        renderer.setNowPlaying(title: "Song", artist: "A", artwork: red)
        XCTAssertEqual(renderer.nowPlayingRevision, rev)
        renderer.setNowPlaying(title: "Other", artist: "A", artwork: red)
        XCTAssertEqual(renderer.nowPlayingRevision, rev + 1)
    }
}

final class NowPlayingPacketTests: XCTestCase {
    func testMediaCardCarriesTitleAlbumArtistNulSeparated() {
        let pkt = DashCommands.nowPlaying(title: "Song", album: "Album", artist: "Artist")
        XCTAssertNotNil(pkt.range(of: Data("Song\u{0}Album\u{0}Artist".utf8)))
    }

    func testRouteCardCanHideTheTurnBubble() {
        let pkt = DashCommands.routeCard(title: "X", projectionOn: true, maneuver: DashCommands.navManeuverNone)
        XCTAssertNotNil(pkt.range(of: Data([0x05, 0x02, 0x00, 0x01, 0xFF])))
    }

    func testAccentsGoAsLatin1() {
        let pkt = DashCommands.nowPlaying(title: "Canción", album: "", artist: "")
        XCTAssertNotNil(pkt.range(of: Data([0x43, 0x61, 0x6E, 0x63, 0x69, 0xF3, 0x6E, 0x00])))
    }

    func testAlbumArtSlices() {
        // Slice value = packet minus the 17-byte header and the 4-byte TLV header.
        func values(_ size: Int) -> [[UInt8]] {
            DashCommands.albumArt(jpeg: Data(repeating: 7, count: size)).map { Array($0.dropFirst(21)) }
        }
        XCTAssertEqual(values(0), [])
        XCTAssertEqual(values(300), [[0, 0x01, 0x2C] + [UInt8](repeating: 7, count: 300), [0xFF]])
        let three = values(2500)
        XCTAssertEqual(three.map { $0[0] }, [0, 1, 0xFF])
        XCTAssertEqual(three.map { $0.count }, [1003, 1001, 501])
        XCTAssertEqual(values(2000).map { $0[0] }, [0, 0xFF])
    }

    func testMediaFieldsTruncatedTo20Chars() {
        let long = String(repeating: "A", count: 30)
        let pkt = DashCommands.nowPlaying(title: long, album: "", artist: "")
        XCTAssertNotNil(pkt.range(of: Data(String(repeating: "A", count: 20).utf8)))
        XCTAssertNil(pkt.range(of: Data(long.utf8)))
    }
}
