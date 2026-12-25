//  LyricsSnapshot.swift (app + widget)
//  What the app hands to the Home Screen / CarPlay widget through the shared App Group folder,
//  and how the widget turns it into a timeline: one entry per lyric, scheduled ahead of time.

import Foundation

enum LyricsStatus: String, Codable, Hashable {
    /// `idle` has nothing to follow, `off` is for one song, and `stopped` is when the app follows no music at all.
    case idle, loading, synced, unsynced, instrumental, notFound, offline, off, stopped

    var message: String {
        switch self {
        case .idle: return "Play something in Apple Music"
        case .loading: return "Finding lyrics…"
        case .synced: return ""
        case .unsynced: return "Lyrics aren't time-synced"
        case .instrumental: return "♪ Instrumental ♪"
        case .notFound: return "No synced lyrics found"
        case .offline: return "Can't reach the lyrics service"
        case .off: return "Lyrics are off for this song"
        case .stopped: return "Lyrics are off"
        }
    }
}

/// What the card and the widget show under the line being sung.
enum SecondLine: String, Codable, CaseIterable {
    case next = "Next Line", translation = "Translation", pronunciation = "Pronunciation"
}

/// The hue of the album cover, for a background that suits it.
struct CoverTint: Codable, Hashable {
    var hue: Double
    var saturation: Double

    /// Red, green and blue for the widget and the card: a strong color, as bright as white text over it allows.
    var strong: [Double] {
        let saturation = min(saturation * 1.8, 0.85)
        let full = [5.0, 3, 1].map { channel in
            let k = (channel + hue * 6).truncatingRemainder(dividingBy: 6)
            return 1 - saturation * max(0, min(k, 4 - k, 1))
        }
        // Yellow looks far brighter than blue, so the same brightness for all would not do.
        let luminance = zip(full, [0.2126, 0.7152, 0.0722]).reduce(0) { $0 + pow($1.0, 2.2) * $1.1 }
        let brightness = min(pow(0.12 / luminance, 1 / 2.2), 0.9)
        return full.map { $0 * brightness }
    }
}

struct LyricsSnapshot: Codable, Equatable {
    var title = ""
    var artist = ""
    var status = LyricsStatus.stopped
    var cues: [LyricCue] = []
    var duration: TimeInterval = 0
    /// Song position at `anchorDate`.
    var anchorPosition: TimeInterval = 0
    var anchorDate = Date.distantPast
    var isPlaying = false
    /// Positive = show lyrics later (the sound reaches the speakers late, as over Bluetooth).
    var delay: TimeInterval = 0
    var secondLine = SecondLine.next
    var tint: CoverTint?

    var songLine: String {
        artist.isEmpty ? title : "\(title) · \(artist)"
    }
}

/// One rendered state of the widget.
struct LyricsFrame: Equatable {
    var date: Date
    var current: String
    var singer: Singer?
    /// The last word of `current`, until it is time to show it. Empty after that, and nil in lines that miss nothing.
    var missing: String?
    /// The translation or pronunciation of `current`, if that is what the person wants to see.
    var extra: String?
    /// The lines around it. Only the large widget has room for more than one.
    var before: LyricCue?
    var after: [LyricCue] = []
    var songLine: String
    /// False for messages such as "Finding lyrics…".
    var isLyric: Bool
    var isPaused = false
    /// In an instrumental gap. iOS counts down to the next line by itself.
    var countdown: ClosedRange<Date>?
    /// Nothing follows the music, so there should be a way to start.
    var isStopped = false

    /// What goes under `current`.
    var next: String { extra ?? after.first?.text ?? "" }
    /// A translation is no new line.
    var nextSinger: Singer? { extra == nil ? after.first?.singer : nil }
    /// All of a translation, which would give the word away.
    var nextMissing: String? { extra == nil ? after.first?.blank?.word : (missing ?? "").isEmpty ? nil : extra }

    static func message(_ status: LyricsStatus, songLine: String = "", date: Date) -> LyricsFrame {
        LyricsFrame(date: date, current: status.message, songLine: songLine, isLyric: false, isStopped: status == .stopped)
    }
}

extension LyricsSnapshot {
    /// The app stops by itself after this long without music.
    static let idleLimit: TimeInterval = 30 * 60

    /// The card at a song position. `headStart` is for a missing word.
    func frame(at position: TimeInterval, date: Date, headStart: TimeInterval = 0) -> LyricsFrame {
        guard status == .synced, !cues.isEmpty else {
            return .message(status, songLine: songLine, date: date)
        }
        let index = cues.index(at: position - delay)
        // Before the first line it is a gap too.
        let cue = index.map { cues[$0] } ?? LyricCue(start: 0, text: "")
        let after = cues.upcoming(after: index, limit: 6)
        var frame = LyricsFrame(date: date, current: cue.isInstrumental ? "♪" : cue.text, singer: cue.singer,
                                before: cues.prefix(index ?? 0).last { !$0.isInstrumental },
                                after: after, songLine: songLine, isLyric: true, isPaused: !isPlaying)
        frame.missing = cue.blank.map { position - delay < $0.until - headStart ? $0.word : "" }
        switch secondLine {
        case .next: break
        case .translation: frame.extra = cue.translation
        case .pronunciation: frame.extra = cue.pronunciation
        }
        if isPlaying, cue.isInstrumental, let next = after.first, next.start - cue.start >= CueBuilder.minimumGap {
            // From the anchor, so that the dates stay the same however often this is asked.
            let zero = anchorDate.addingTimeInterval(delay - anchorPosition)
            frame.countdown = zero.addingTimeInterval(cue.start)...zero.addingTimeInterval(next.start)
        }
        return frame
    }

    func position(at date: Date) -> TimeInterval {
        guard isPlaying else { return anchorPosition }
        return max(0, anchorPosition + date.timeIntervalSince(anchorDate))
    }

    /// Every remaining card of this song with the moment it is due.
    /// `reload` is when the widget should ask again: just after the song, so that it finds the
    /// next song's lyrics even if iOS skipped the app's own reload request. Once more 4 s later, as
    /// the app may not have saved the next song yet, and then no more.
    /// If the app is gone by then, or for longer than it waits in a pause, the widget offers to start it.
    func timeline(from now: Date, limit: Int = 120) -> (frames: [LyricsFrame], reload: Date?) {
        let position = position(at: now)
        guard isPlaying else {
            let frame = frame(at: anchorPosition, date: now)
            return (frame.isStopped ? [frame] : [frame, .message(.stopped, date: now + Self.idleLimit + 60)], nil)
        }

        if duration > 0, position > duration + 5 {
            return ([.message(.stopped, date: now)], nil)
        }

        func date(forPosition p: TimeInterval) -> Date { now.addingTimeInterval(p - position) }
        // The hair before the first request keeps rounding from asking for the same moment again.
        let request = position < duration + 1.999 ? duration + 2 : duration + 6
        let songEnd = duration > 0 ? date(forPosition: request) : nil
        var frames = [frame(at: position, date: now, headStart: Blank.headStart)]
        guard status == .synced else { return (frames, songEnd) }

        let changes = cues.flatMap { [$0.start] + ($0.blank.map { [$0.until - Blank.headStart] } ?? []) }
        for change in changes where change + delay > position {
            if frames.count == limit {
                return (frames, date(forPosition: change + delay))
            }
            // The hair past the cue's start keeps rounding from picking the cue before it.
            frames.append(frame(at: change + delay + 0.001, date: date(forPosition: change + delay), headStart: Blank.headStart))
        }
        return (frames, songEnd ?? frames.last?.date.addingTimeInterval(30))
    }
}

// MARK: - Shared storage

enum SharedStore {
    static let widgetKind = "LyricsWidget"

    private static var fileURL: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "SenandungAppGroup") as? String else { return nil }
        #if canImport(Darwin)
        return FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("snapshot.json")
        #else
        return nil
        #endif
    }

    static var isAvailable: Bool { fileURL != nil }

    static func save(_ snapshot: LyricsSnapshot) {
        guard let fileURL, let data = try? JSONEncoder().encode(snapshot) else { return }
        #if canImport(Darwin)
        // Readable while the phone is locked: that is how CarPlay is normally used.
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #endif
    }

    static func load() -> LyricsSnapshot {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(LyricsSnapshot.self, from: data)
        else { return LyricsSnapshot() }
        return snapshot
    }
}
