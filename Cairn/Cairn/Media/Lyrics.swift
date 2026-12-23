import Foundation

/// Where the song is: Spotify and Apple Music only report the position now and then,
/// so the dash counts on from the last report.
struct PlaybackClock: Equatable {
    var elapsed: TimeInterval = 0
    var at = Date()
    var playing = false
    func position(_ now: Date = Date()) -> TimeInterval { playing ? elapsed + now.timeIntervalSince(at) : elapsed }
}

/// Time-synced lyrics (LRC) from LRCLIB: free, no key.
struct Lyrics: Equatable {
    struct Line: Equatable { let time: TimeInterval; let text: String }
    let lines: [Line]

    /// Line being sung at `t` seconds; nil before the first one.
    func index(at t: TimeInterval) -> Int? { lines.lastIndex { $0.time <= t } }

    /// "[01:23.45] text" lines; tags like [ar:Artist] are skipped.
    static func parse(_ lrc: String) -> Lyrics? {
        var lines: [Line] = []
        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw)
            var times: [TimeInterval] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let parts = rest[rest.index(after: rest.startIndex)..<close].split(separator: ":")
                guard parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) else { break }
                times.append(m * 60 + s)
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            lines += times.map { Line(time: $0, text: text) }
        }
        lines.sort { $0.time < $1.time }
        return lines.isEmpty ? nil : Lyrics(lines: lines)
    }

    private struct Hit: Decodable { let syncedLyrics: String? }

    /// Exact match first (needs album + length), then a search. nil: none found or no internet.
    static func fetch(title: String, artist: String, album: String, duration: TimeInterval) async -> Lyrics? {
        if !album.isEmpty, duration > 0 {
            var get = URLComponents(string: "https://lrclib.net/api/get")!
            get.queryItems = [URLQueryItem(name: "track_name", value: title),
                              URLQueryItem(name: "artist_name", value: artist),
                              URLQueryItem(name: "album_name", value: album),
                              URLQueryItem(name: "duration", value: String(Int(duration.rounded())))]
            if let hit: Hit = await load(get.url!), let lyrics = hit.syncedLyrics.flatMap(parse) { return lyrics }
        }
        var search = URLComponents(string: "https://lrclib.net/api/search")!
        search.queryItems = [URLQueryItem(name: "track_name", value: title),
                             URLQueryItem(name: "artist_name", value: artist)]
        let hits: [Hit] = await load(search.url!) ?? []
        return hits.lazy.compactMap { $0.syncedLyrics.flatMap(parse) }.first
    }

    private static func load<T: Decodable>(_ url: URL) async -> T? {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Cairn-dash/1.0", forHTTPHeaderField: "User-Agent")   // LRCLIB asks clients to name themselves
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
