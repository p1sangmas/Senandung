//  Trip.swift
//  What was played on a drive with CarPlay, for the recap.
//  Foundation only, so this logic can be tested without a phone.

import Foundation

struct Trip: Codable, Equatable {
    /// A song that counted. One that was played twice is in the list twice.
    struct Play: Codable, Equatable {
        var title: String
        var artist: String
        /// For how long it could be heard, whatever part of the song that was.
        var seconds: TimeInterval = 0
        var tint: CoverTint?

        func isSameSong(as other: Play) -> Bool { title == other.title && artist == other.artist }
    }

    /// When the first song counted.
    var date: Date
    var plays: [Play]

    var seconds: TimeInterval { plays.reduce(0) { $0 + $1.seconds } }

    /// Every play of the song that was played most. Of several, the one listened to longest.
    var topPlays: [Play] {
        Dictionary(grouping: plays) { [$0.title, $0.artist] }.values
            .map { (plays: $0, seconds: $0.reduce(0) { $0 + $1.seconds }) }
            .max { ($0.plays.count, $0.seconds) < ($1.plays.count, $1.seconds) }?.plays ?? []
    }
}

/// Keeps the last trip only. This is what gets stored, so that a trip goes on after iOS quit the app.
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
            trip = Trip(date: now, plays: [])
            isOver = false
        }
        trip?.plays.append(play)
        return !hadCounted
    }
}
