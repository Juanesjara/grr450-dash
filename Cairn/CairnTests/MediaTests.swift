import XCTest
@testable import Cairn

final class MediaCommandRouterTests: XCTestCase {
    func testCapturedJoystickCodesMapToTransport() {
        XCTAssertEqual(MediaCommandRouter.command(forButtonCode: 0x13), .nextTrack)        // RIGHT
        XCTAssertEqual(MediaCommandRouter.command(forButtonCode: 0x14), .previousTrack)    // LEFT
        XCTAssertEqual(MediaCommandRouter.command(forButtonCode: 0x15), .togglePlayPause)  // DOWN
        XCTAssertEqual(MediaCommandRouter.command(forButtonCode: 0x18), .togglePlayPause)  // CLICK
    }

    func testUnknownCodesAreIgnored() {
        XCTAssertNil(MediaCommandRouter.command(forButtonCode: 0x00))
        XCTAssertNil(MediaCommandRouter.command(forButtonCode: 0xFF))
        // Zoom codes (0x05/0x06/0x09/0x0A) are nav actions, not media commands.
        XCTAssertNil(MediaCommandRouter.command(forButtonCode: DashCommands.btn05))
        XCTAssertNil(MediaCommandRouter.command(forButtonCode: DashCommands.btn06))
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

final class NowPlayingPacketTests: XCTestCase {
    func testMediaCardCarriesTitleAlbumArtistNulSeparated() {
        let pkt = DashCommands.nowPlaying(title: "Song", album: "Album", artist: "Artist")
        XCTAssertNotNil(pkt.range(of: Data("Song\u{0}Album\u{0}Artist".utf8)))
    }

    func testMediaFieldsTruncatedTo20Chars() {
        let long = String(repeating: "A", count: 30)
        let pkt = DashCommands.nowPlaying(title: long, album: "", artist: "")
        XCTAssertNotNil(pkt.range(of: Data(String(repeating: "A", count: 20).utf8)))
        XCTAssertNil(pkt.range(of: Data(long.utf8)))
    }
}
