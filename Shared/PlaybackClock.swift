//  PlaybackClock.swift (app + widget)
//  Decides where the song really is.
//
//  On screen, Apple Music's reported position is live. Once the phone is locked it can freeze and
//  wrongly say "paused" while the music plays on. So the clock keeps an anchor (position + the
//  moment it was read) and runs forward from it by itself until a fresh reading arrives.

import Foundation

/// What Apple Music reported at one instant.
struct PlayerReading {
    var trackID: String
    var position: TimeInterval
    var duration: TimeInterval
    var isPlaying: Bool
    /// The app is on screen, so `isPlaying` and `position` can be trusted.
    var isOnScreen: Bool
    var isLocked: Bool = false
    var date: Date
}

struct PlaybackClock {
    enum Event: Equatable { case none, newTrack, seek, paused, resumed }

    /// A jump bigger than this is a seek, not reporting jitter.
    static let seekThreshold: TimeInterval = 1
    /// Off screen, readings must have been live for this long before a freeze counts as a pause.
    static let proofOfLife: TimeInterval = 20
    static let freezeDelay: TimeInterval = 2
    /// If the phone locks this soon after a "pause", the pause was probably the lock itself.
    static let lockGrace: TimeInterval = 15
    /// Fresh copies during a long stall are at least this far apart. Longer than any wait for a widget
    /// reload, so they can't keep putting one off, and slow enough for the Live Activity's update limit.
    static let driftInterval: TimeInterval = 3

    /// Turn off if lyrics stop while music keeps playing on a locked phone.
    var detectsPauseWhenLocked = true

    private(set) var trackID: String?
    private(set) var duration: TimeInterval = 0
    private(set) var anchorPosition: TimeInterval = 0
    private(set) var anchorDate = Date.distantPast
    private(set) var isPlaying = false

    private var lastReported: TimeInterval = -1
    private var isStuck = false
    private var lastFreshAt = Date.distantPast
    private var liveSince: Date?
    private var wasOnScreen = true
    private var wasLocked = false
    private var assumedPauseAt: Date?

    init() {}

    func position(at date: Date) -> TimeInterval {
        guard isPlaying else { return anchorPosition }
        let raw = anchorPosition + date.timeIntervalSince(anchorDate)
        return duration > 0 ? min(max(0, raw), duration) : max(0, raw)
    }

    mutating func reset() {
        let setting = detectsPauseWhenLocked
        self = PlaybackClock()
        detectsPauseWhenLocked = setting
    }

    mutating func ingest(_ r: PlayerReading) -> Event {
        let contextChanged = r.isOnScreen != wasOnScreen || r.isLocked != wasLocked
        let justLocked = r.isLocked && !wasLocked
        wasOnScreen = r.isOnScreen
        wasLocked = r.isLocked

        let isNew = r.trackID != trackID
        let isFresh = isNew || r.position != lastReported
        let advanced = !isNew && r.position > lastReported
        lastReported = r.position
        isStuck = !isFresh

        if isNew {
            let isFirst = trackID == nil
            trackID = r.trackID
            duration = r.duration
            // Off screen "paused" can't be believed, and songs normally change because one plays. But the
            // Control Center button may start this while paused. If that is wrong, the position soon moves.
            isPlaying = r.isOnScreen || (isFirst && !r.isLocked) ? r.isPlaying : true
            anchor(r.position, r.date)
            lastFreshAt = r.date
            liveSince = r.date
            assumedPauseAt = nil
            return .newTrack
        }
        if r.duration > 0 { duration = r.duration }

        if r.isOnScreen {
            liveSince = r.date
            lastFreshAt = r.date
            assumedPauseAt = nil
            return settle(playing: r.isPlaying, at: r.position, r.date)
        }

        // Off screen from here on.
        if contextChanged { liveSince = nil }
        if isFresh {
            if liveSince == nil || r.date.timeIntervalSince(lastFreshAt) > Self.freezeDelay { liveSince = r.date }
            lastFreshAt = r.date
            assumedPauseAt = nil
            // Moving forward proves it plays. A jump back is a seek and proves nothing.
            return settle(playing: advanced ? true : isPlaying, at: r.position, r.date)
        }

        // The reading is frozen.
        if justLocked, let pausedAt = assumedPauseAt, r.date.timeIntervalSince(pausedAt) < Self.lockGrace {
            // The freeze was the phone locking. Go on as if nothing had happened.
            assumedPauseAt = nil
            anchorPosition += r.date.timeIntervalSince(pausedAt)
            anchorDate = r.date
            isPlaying = true
            return .resumed
        }
        if detectsPauseWhenLocked, isPlaying, !r.isPlaying,
           let since = liveSince, lastFreshAt.timeIntervalSince(since) >= Self.proofOfLife,
           r.date.timeIntervalSince(lastFreshAt) >= Self.freezeDelay {
            isPlaying = false
            assumedPauseAt = lastFreshAt
            anchor(r.position, r.date)
            return .paused
        }
        return .none
    }

    /// Seconds until Apple Music has to be asked again: when the next line is due, but at least this often.
    /// On screen, slower checks would turn buffering into one seek after another. Off screen, a pause shows
    /// only as a position that stays frozen for `freezeDelay`.
    func wait(until due: TimeInterval?, at date: Date) -> TimeInterval {
        guard isPlaying else { return 2 }
        let usual = wasOnScreen ? 0.5 : 1
        let left = (due ?? .infinity) - anchorPosition - date.timeIntervalSince(anchorDate)
        // While a song buffers, the next line stays just as far away: don't ask 100 times a second.
        return left > 0 ? min(usual, max(left, isStuck ? 0.05 : 0) + 0.01) : usual
    }

    /// True when the clock ran past the end and nothing has confirmed the next song yet.
    func isPastEnd(at date: Date) -> Bool {
        isPlaying && duration > 0 && anchorPosition + date.timeIntervalSince(anchorDate) > duration + 1
    }

    /// True when the widget's copy no longer matches. Buffering makes no event: this clock follows each
    /// reading in small steps, while the copy runs on by itself.
    func hasDrifted(from copy: LyricsSnapshot) -> Bool {
        guard anchorDate.timeIntervalSince(copy.anchorDate) >= Self.driftInterval else { return false }
        // The copy runs on past the end of the song. That is not drift.
        let end = duration > 0 ? duration : .infinity
        return abs(min(copy.position(at: anchorDate), end) - min(anchorPosition, end)) > Self.seekThreshold
    }

    private mutating func settle(playing: Bool, at position: TimeInterval, _ date: Date) -> Event {
        let expected = self.position(at: date)
        let was = isPlaying
        isPlaying = playing
        anchor(position, date)
        if was != playing { return playing ? .resumed : .paused }
        // A song can run past its listed length, where the expected position stops. That is no seek.
        let reported = duration > 0 ? min(position, duration) : position
        return abs(reported - expected) > Self.seekThreshold ? .seek : .none
    }

    private mutating func anchor(_ position: TimeInterval, _ date: Date) {
        anchorPosition = max(0, position)
        anchorDate = date
    }
}
