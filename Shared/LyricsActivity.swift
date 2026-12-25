//  LyricsActivity.swift (app + widget)
//  The Live Activity's data. One activity runs for the whole session and is updated for each
//  lyric and each new song, because iOS does not let an app start one while it is off screen.

import ActivityKit
import Foundation

struct LyricsActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var current: String
        var next: String
        var songLine: String
        var isLyric: Bool
        var isPaused: Bool
        /// When the song started and ends, for a progress bar that moves without updates.
        var songStart: Date?
        var songEnd: Date?
        /// In an instrumental gap, until the next line.
        var countdown: ClosedRange<Date>?
        /// The timing of this song, which the card has buttons for.
        var songDelay = 0.0
        var tint: CoverTint?
        /// Also for a song without lyrics, unlike `isPaused`. nil in a card from an earlier version of the app.
        var isPlaying: Bool?
        /// Of `current` and of `next`, while Everybody Sings is on.
        var singer: Singer?
        var nextSinger: Singer?
        /// What `current` and `next` still leave out, while Finish the Line is on. Empty once it has appeared.
        var missing: String?
        var nextMissing: String?
    }
}
