//  LRCLIB.swift
//  Finds time-synced lyrics on LRCLIB (lrclib.net), a free community database with no API key.
//  Apple does not give third-party apps the text of Apple Music's own lyrics.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct SongQuery: Equatable {
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval

    var cacheKey: String { "\(title)|\(artist)|\(Int(duration.rounded()))".lowercased() }
}

struct LRCLIBTrack: Codable, Equatable {
    var id: Int?
    var trackName: String?
    var artistName: String?
    var albumName: String?
    var duration: Double?
    var instrumental: Bool?
    var plainLyrics: String?
    var syncedLyrics: String?

    var hasSynced: Bool { !(syncedLyrics ?? "").isEmpty }
}

struct LyricsResult: Codable, Equatable {
    var status: LyricsStatus
    var cues: [LyricCue] = []
    /// Which LRCLIB entry this is, or `LyricsVersion.own`.
    var id: Int?
    /// The person's own lyrics as they wrote them, to change them later.
    var lrc: String?
}

/// One of the entries that LRCLIB has for a song, to choose from when the lyrics are wrong.
struct LyricsVersion: Identifiable, Equatable {
    /// The choice of having no lyrics for a song. LRCLIB's own numbers start at 1.
    static let off = 0
    /// Lyrics that the person added.
    static let own = -1

    var id: Int
    var album: String
    var duration: TimeInterval
    var firstLine: String
}

actor LyricsService {
    private var memory: [String: LyricsResult] = [:]
    private let session: URLSession
    private let folder: URL
    /// The requests that wait for their turn, and first the one being sent.
    private var queue: [UUID] = []
    /// LRCLIB wants no request before this.
    private var nextStart = ContinuousClock.now
    /// How long a song may keep loading because LRCLIB asked for a break.
    static let patience = Duration.seconds(20)

    init(configuration: URLSessionConfiguration = .default) {
        configuration.timeoutIntervalForRequest = 8
        session = URLSession(configuration: configuration)
        let files = FileManager.default
        // Not in Caches, which iOS empties when space runs low: a saved playlist and the person's own lyrics must stay.
        let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = support.appendingPathComponent("Lyrics", isDirectory: true)
        try? files.createDirectory(at: support, withIntermediateDirectories: true)
        // Where they were before. Does nothing once they have moved.
        try? files.moveItem(at: files.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Lyrics"), to: folder)
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// `choice` is the `LyricsVersion` that the person picked, if any.
    func lyrics(for song: SongQuery, choice: Int? = nil, patience: Duration = patience) async -> LyricsResult {
        if choice == LyricsVersion.off { return LyricsResult(status: .off) }
        let key = choice.map { "\(song.cacheKey)|\($0)" } ?? song.cacheKey
        if let hit = memory[key] ?? readCache(key) {
            memory[key] = hit
            return hit
        }
        // Mobile data drops out in a moving car: try again before giving up, and cache no failure.
        for attempt in 0..<4 {
            guard nextStart - .now <= patience else { break }
            try? await Task.sleep(until: max(nextStart, .now + .seconds(3 * attempt)))
            if Task.isCancelled { break }
            if let result = try? await lookUp(song, choice: choice) {
                memory[key] = result
                if [.synced, .instrumental].contains(result.status) { try? writeCache(result, key) }
                return result
            }
        }
        return LyricsResult(status: .offline)
    }

    /// True when the song needs no network.
    func isSaved(_ song: SongQuery) -> Bool {
        [song.cacheKey, ownKey(song)].contains { FileManager.default.fileExists(atPath: cacheFile($0).path) }
    }

    // MARK: The person's own lyrics

    private func ownKey(_ song: SongQuery) -> String { "\(song.cacheKey)|\(LyricsVersion.own)" }

    func ownLyrics(for song: SongQuery) -> String? { readCache(ownKey(song))?.lrc }

    func saveOwnLyrics(_ lrc: String, for song: SongQuery) throws {
        let result = LyricsResult(status: .synced, cues: CueBuilder.cues(from: LRCParser.parse(lrc)),
                                  id: LyricsVersion.own, lrc: lrc)
        try writeCache(result, ownKey(song))
        memory[ownKey(song)] = result
    }

    func deleteOwnLyrics(for song: SongQuery) {
        memory[ownKey(song)] = nil
        try? FileManager.default.removeItem(at: cacheFile(ownKey(song)))
    }

    /// The time-synced entries for a song, the most likely one first.
    func versions(of song: SongQuery) async throws -> [LyricsVersion] {
        var tracks: [LRCLIBTrack] = []
        for items in searches(for: song) { tracks += try await get("search", items) ?? [] }
        return SongMatcher.versions(tracks, for: song)
    }

    private func searches(for song: SongQuery) -> [[URLQueryItem]] {
        let artist = SongMatcher.mainArtist(song.artist)
        let title = SongMatcher.cleanTitle(song.title)
        return [
            [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)],
            [URLQueryItem(name: "q", value: "\(title) \(artist)")],
        ]
    }

    private func lookUp(_ song: SongQuery, choice: Int?) async throws -> LyricsResult {
        // 0. The person's own choice. If LRCLIB has dropped it, look as usual.
        if let choice, choice > 0, let track: LRCLIBTrack = try await get("get/\(choice)", []), let found = result(from: track) {
            return found
        }
        var fallback = LyricsStatus.notFound

        // 1. Exact: LRCLIB accepts this only with an artist and a sensible length.
        if !song.artist.isEmpty, (1...3600).contains(song.duration) {
            var items = [URLQueryItem(name: "track_name", value: song.title),
                         URLQueryItem(name: "artist_name", value: song.artist),
                         URLQueryItem(name: "duration", value: String(Int(song.duration.rounded())))]
            if !song.album.isEmpty { items.append(URLQueryItem(name: "album_name", value: song.album)) }
            if let track: LRCLIBTrack = try await get("get", items) {
                if let found = result(from: track) { return found }
                if !(track.plainLyrics ?? "").isEmpty { fallback = .unsynced }
            }
        }

        // 2. Looser searches. A result must match the length and the artist or title.
        for items in searches(for: song) {
            let tracks: [LRCLIBTrack] = try await get("search", items) ?? []
            if let best = SongMatcher.best(tracks, for: song), let found = result(from: best) { return found }
            if tracks.contains(where: { SongMatcher.isSameRecording($0, song) && !($0.plainLyrics ?? "").isEmpty }) {
                fallback = .unsynced
            }
        }
        return LyricsResult(status: fallback)
    }

    private func result(from track: LRCLIBTrack) -> LyricsResult? {
        if let lrc = track.syncedLyrics, !lrc.isEmpty {
            let cues = CueBuilder.cues(from: LRCParser.parse(lrc))
            if !cues.isEmpty { return LyricsResult(status: .synced, cues: cues, id: track.id) }
        }
        return track.instrumental == true ? LyricsResult(status: .instrumental, id: track.id) : nil
    }

    /// nil = LRCLIB has nothing for this query. Throws when it is worth trying again.
    private func get<T: Decodable>(_ endpoint: String, _ items: [URLQueryItem]) async throws -> T? {
        guard var parts = URLComponents(string: "https://lrclib.net/api/\(endpoint)") else { return nil }
        if !items.isEmpty { parts.queryItems = items }
        // "+" in a query means a space to many servers ("Me + You").
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("Senandung v1.0 (https://github.com/p1sangmas/Senandung)", forHTTPHeaderField: "User-Agent")

        // One at a time, as LRCLIB asks: an actor alone lets others in while a request waits for its answer.
        let turn = UUID()
        queue.append(turn)
        defer { queue.removeAll { $0 == turn } }
        while queue.first != turn || .now < nextStart {
            guard nextStart - .now <= Self.patience else { throw URLError(.badServerResponse) }
            try await Task.sleep(until: max(nextStart, .now + .milliseconds(100)))
        }
        defer { nextStart = max(nextStart, .now + .milliseconds(.random(in: 200...500))) }

        let (data, response) = try await session.data(for: request)
        let http = response as? HTTPURLResponse
        let code = http?.statusCode ?? 0
        if code == 429 || code == 503, let seconds = http?.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init) {
            // A little longer, so that not every app comes back at the same moment.
            nextStart = .now + .seconds(Double(seconds) * .random(in: 1...1.3))
        }
        if code == 429 || code >= 500 || code == 0 { throw URLError(.badServerResponse) }
        guard code == 200 else { return nil }
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: Disk cache, so a song you have played before needs no network

    private func cacheFile(_ key: String) -> URL {
        // FNV-1a: a stable name (Swift's own hash changes at every launch).
        let hash = key.utf8.reduce(UInt64(0xcbf29ce484222325)) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
        return folder.appendingPathComponent(String(hash, radix: 16) + ".json")
    }

    private func readCache(_ key: String) -> LyricsResult? {
        guard let data = try? Data(contentsOf: cacheFile(key)) else { return nil }
        return try? JSONDecoder().decode(LyricsResult.self, from: data)
    }

    private func writeCache(_ result: LyricsResult, _ key: String) throws {
        try JSONEncoder().encode(result).write(to: cacheFile(key), options: .atomic)
    }
}

/// Matching rules, kept separate so they can be tested.
enum SongMatcher {
    static let durationTolerance: TimeInterval = 3

    static func best(_ tracks: [LRCLIBTrack], for song: SongQuery) -> LRCLIBTrack? {
        let same = tracks.filter { isSameRecording($0, song) }
        let candidates = same.filter(\.hasSynced)
        if candidates.isEmpty { return same.first { $0.instrumental == true } }
        return candidates.min { score($0, song) < score($1, song) }
    }

    /// Everything with lyrics, without copies of the same text.
    static func versions(_ tracks: [LRCLIBTrack], for song: SongQuery) -> [LyricsVersion] {
        var seen = Set<String>()
        return tracks.filter { $0.hasSynced && $0.id != nil }
            .sorted { score($0, song) < score($1, song) }
            .filter { seen.insert($0.syncedLyrics ?? "").inserted }
            .prefix(20)
            .map { track in
                let lines = LRCParser.parse(track.syncedLyrics ?? "")
                return LyricsVersion(id: track.id ?? 0, album: track.albumName ?? "", duration: track.duration ?? 0,
                                     firstLine: lines.first { !$0.text.isEmpty }?.text ?? "")
            }
    }

    /// Same length and same title. The artist may differ only when the titles match exactly, because
    /// names are often written in another script (周杰倫 / Jay Chou). No lyrics beat wrong lyrics.
    static func isSameRecording(_ track: LRCLIBTrack, _ song: SongQuery) -> Bool {
        let title = similarity(track.trackName, song.title)
        let artist = similarity(track.artistName, song.artist)
        guard song.duration > 0 else { return title != .none && artist != .none }
        guard abs((track.duration ?? -100) - song.duration) <= durationTolerance else { return false }
        return title == .exact || (title == .partial && artist != .none)
    }

    private static func score(_ track: LRCLIBTrack, _ song: SongQuery) -> Double {
        func penalty(_ s: Similarity) -> Double { s == .exact ? 0 : s == .partial ? 2 : 10 }
        return abs((track.duration ?? 0) - song.duration)
            + penalty(similarity(track.artistName, song.artist))
            + penalty(similarity(track.trackName, song.title))
    }

    enum Similarity { case none, partial, exact }

    static func similarity(_ a: String?, _ b: String) -> Similarity {
        let x = normalized(cleanTitle(a ?? "")), y = normalized(cleanTitle(b))
        guard !x.isEmpty, !y.isEmpty else { return .none }
        if x == y { return .exact }
        let (short, long) = x.count < y.count ? (x, y) : (y, x)
        // "Go" is in too many titles to mean anything. Two Chinese characters do mean something.
        let isLongEnough = short.count >= 4 || (short.count >= 2 && !short.allSatisfy(\.isASCII))
        return isLongEnough && long.contains(short) ? .partial : .none
    }

    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    /// "Song (feat. X) [Remastered]" and "Song - Remastered 2011" become "Song".
    static func cleanTitle(_ title: String) -> String {
        var result = title.replacingOccurrences(of: "\\s*[(\\[（【][^)\\]）】]*[)\\]）】]", with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\s+(feat\\.?|ft\\.?|featuring)\\s.*$", with: "",
                                             options: [.regularExpression, .caseInsensitive])
        if let dash = result.range(of: " - ") { result = String(result[..<dash.lowerBound]) }
        result = result.trimmingCharacters(in: .whitespaces)
        return result.isEmpty ? title : result
    }

    /// "A & B", "A, B" and "A feat. B" become "A".
    static func mainArtist(_ artist: String) -> String {
        let cut = artist.replacingOccurrences(of: "\\s+(feat\\.?|ft\\.?|featuring)\\s.*$", with: "",
                                              options: [.regularExpression, .caseInsensitive])
        let first = cut.split(whereSeparator: { ",&、".contains($0) }).first.map(String.init) ?? artist
        let trimmed = first.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? artist : trimmed
    }
}
