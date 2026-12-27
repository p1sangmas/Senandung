//  Trip.swift
//  What was played on each drive with CarPlay, for the recap and the history.
//  Foundation only, so this logic can be tested without a phone.

import Foundation

struct Trip: Codable, Equatable, Identifiable {
    /// A song that counted. One that was played twice is in the list twice.
    struct Play: Codable, Equatable {
        var title: String
        var artist: String
        /// For how long it could be heard, whatever part of the song that was.
        var seconds: TimeInterval = 0
        var tint: CoverTint?

        func isSameSong(as other: Play) -> Bool { title == other.title && artist == other.artist }
    }

    /// When the first song counted. No two trips share it, and it never changes.
    var date: Date
    var plays: [Play]

    var id: Date { date }

    var seconds: TimeInterval { plays.reduce(0) { $0 + $1.seconds } }

    /// Every play of the song that was played most. Of several, the one listened to longest.
    var topPlays: [Play] {
        Dictionary(grouping: plays) { [$0.title, $0.artist] }.values
            .map { (plays: $0, seconds: $0.reduce(0) { $0 + $1.seconds }) }
            .max { ($0.plays.count, $0.seconds) < ($1.plays.count, $1.seconds) }?.plays ?? []
    }
}

/// Counts the last trip. This is what gets stored, so that a trip goes on after iOS quit the app.
struct TripLog: Codable {
    /// After a longer time away from the car, or with lyrics off, the next song starts another trip.
    static let longestStop: TimeInterval = 30 * 60
    /// Skipped songs don't count.
    static let countsAfter: TimeInterval = 30
    /// The app checks every 2 seconds or more often. If it took longer than this, iOS had stopped the app.
    static let longestCheck: TimeInterval = 10

    private(set) var trip: Trip?
    /// The recap stays until the next trip has a song that counts.
    private(set) var isOver = true
    /// Trips on their way into the history. Optional, because v1.0 stored none.
    fileprivate(set) var past: [Trip]?
    private var play: Trip.Play?
    private var position: TimeInterval = 0
    private var isPlaying = false
    /// The last check in the car.
    private var date = Date.distantPast

    /// For every check while the iPhone is connected to the car. `position` is what Apple Music says, which
    /// may stand still on a locked phone. Returns true when a song has just counted.
    mutating func follow(_ song: Trip.Play?, at position: TimeInterval, isPlaying: Bool, date now: Date) -> Bool {
        let gap = max(0, now.timeIntervalSince(date))
        if gap >= Self.longestStop {
            isOver = true
            play = nil
            self.isPlaying = false
        }
        var hasCounted = false
        if self.isPlaying, gap <= Self.longestCheck { hasCounted = hear(gap, now) }

        // Back at the start since the last check: on repeat, or played again. After a call, Apple Music may
        // go back a few seconds, which is neither.
        let isAgain = position < self.position - 10 && position < gap + 3
        if let song, let play, !isAgain, song.isSameSong(as: play) {
            self.play?.tint = song.tint ?? play.tint // the cover may come late
        } else {
            play = song
            self.position = 0
        }
        // The music may have stopped together with the app. Only how far the song got is certain.
        if self.isPlaying, gap > Self.longestCheck {
            hasCounted = hear(min(gap, max(0, position - self.position)), now)
        }

        self.position = position
        self.isPlaying = isPlaying
        date = now
        return hasCounted
    }

    /// Out of the car, or lyrics are off: what plays until the next check isn't part of the trip.
    mutating func pause() { isPlaying = false }

    private mutating func hear(_ seconds: TimeInterval, _ now: Date) -> Bool {
        guard var play else { return false }
        let hadCounted = play.seconds >= Self.countsAfter
        play.seconds += seconds
        self.play = play
        guard play.seconds >= Self.countsAfter else { return false }
        if hadCounted {
            trip?.plays.removeLast()
        } else if isOver {
            if let trip { past = (past ?? []) + [trip] }
            trip = Trip(date: now, plays: [])
            isOver = false
        }
        trip?.plays.append(play)
        return !hadCounted
    }

    fileprivate mutating func delete(_ ids: Set<Trip.ID>) {
        past?.removeAll { ids.contains($0.id) }
        // Forgets the song too, so that a drive that goes on starts another trip.
        if let trip, ids.contains(trip.id) { self = TripLog(past: past) }
    }
}

/// The trips before the last one, the oldest first. In a file, because a year of them can take a megabyte.
struct TripHistory {
    private let file: URL
    /// nil when there is a file that can't be read. It stays as it is, and new trips stay in the log.
    private var trips: [Trip]?

    init(file: URL) {
        self.file = file
        do {
            trips = try JSONDecoder().decode([Trip].self, from: Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            trips = []
        } catch {}
    }

    /// Together with those in the log. If iOS quit the app before it stored the log, a trip is in both.
    func all(with log: TripLog) -> [Trip] { adding((log.past ?? []) + [log.trip].compactMap { $0 }) }

    private func adding(_ newer: [Trip]) -> [Trip] {
        (trips ?? []).filter { trip in !newer.contains { $0.id == trip.id } } + newer
    }

    /// Call before the log is stored. It lets go of a trip only when the file has it.
    mutating func take(from log: inout TripLog) {
        guard trips != nil, let past = log.past, write(adding(past)) else { return }
        log.past = nil
    }

    mutating func delete(_ ids: Set<Trip.ID>, from log: inout TripLog) {
        log.delete(ids)
        guard let trips, trips.contains(where: { ids.contains($0.id) }) else { return }
        _ = write(trips.filter { !ids.contains($0.id) })
    }

    private mutating func write(_ trips: [Trip]) -> Bool {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(trips).write(to: file, options: .atomic)
        } catch { return false }
        self.trips = trips
        return true
    }
}
