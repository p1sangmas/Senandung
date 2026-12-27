//  Checks the sync logic on a Mac, without a phone. Not part of the app. From the project folder:
//  swiftc -o /tmp/senandung-tests Shared/Lyrics.swift Shared/Singers.swift Shared/Blanks.swift Shared/LyricsSnapshot.swift Shared/PlaybackClock.swift App/LRCLIB.swift App/Pronunciation.swift App/Trip.swift Tests/main.swift && /tmp/senandung-tests

import Foundation

let start = Date(timeIntervalSinceReferenceDate: 0)

// Lines with one timestamp share a cue: of two cues with one start, only the last is ever seen.
let cues = CueBuilder.cues(from: LRCParser.parse("[00:10]one\n[00:10]two\n[00:10]three\n[00:15]four"))
precondition(cues == [LyricCue(start: 10, text: "one\ntwo\nthree"), LyricCue(start: 15, text: "four")])

// After a song the widget asks for a reload twice, always in the future, and then stops.
for late in [0, 0.05, 1] {
    var snapshot = LyricsSnapshot(status: .synced, cues: cues, duration: 187.333, isPlaying: true)
    snapshot.anchorDate = start
    var now = start, requests = 0
    while let reload = snapshot.timeline(from: now).reload {
        precondition(reload > now)
        now = reload.addingTimeInterval(late)
        requests += 1
        precondition(requests <= 2)
    }
}

/// Plays a song past the clock, checking as often as the clock asks for. The player reports nothing by
/// itself here, so this is the slowest that the app ever notices something.
func follow(seconds: Double, duration: Double = 200, lines: [Double] = [], isOnScreen: Bool = true, isLocked: Bool? = nil,
            track: (Double) -> String = { _ in "song" }, isPlaying: (Double) -> Bool = { _ in true },
            position: (Double) -> Double) -> (events: [(event: PlaybackClock.Event, time: Double)], checks: [Double],
                                              corrections: Int, clock: PlaybackClock, copy: LyricsSnapshot) {
    var clock = PlaybackClock(), copy = LyricsSnapshot(), corrections = 0, time = 0.0
    var events: [(event: PlaybackClock.Event, time: Double)] = [], checks: [Double] = []
    while time <= seconds {
        let now = start.addingTimeInterval(time)
        let event = clock.ingest(PlayerReading(trackID: track(time), position: position(time), duration: duration,
                                               isPlaying: isPlaying(time), isOnScreen: isOnScreen,
                                               isLocked: isLocked ?? !isOnScreen, date: now))
        let hasDrifted = event == .none && clock.hasDrifted(from: copy)
        if hasDrifted { corrections += 1 }
        if event != .none { events.append((event, time)) }
        if event != .none || hasDrifted {
            copy.anchorPosition = clock.anchorPosition
            copy.anchorDate = clock.anchorDate
            copy.isPlaying = clock.isPlaying
        }
        checks.append(time)
        time += clock.wait(until: lines.first { $0 > clock.position(at: now) }, at: now)
    }
    return (events, checks, corrections, clock, copy)
}

// Ten seconds of buffering on screen: the widget's copy is corrected, steady play leaves it alone, and
// neither looks like a seek.
for stall in [0.0, 10] {
    let run = follow(seconds: 30) { $0 < 10 ? $0 : max(10, $0 - stall) }
    precondition(abs(run.copy.position(at: start.addingTimeInterval(30)) - (30 - stall)) <= PlaybackClock.seekThreshold)
    precondition((run.corrections > 0) == (stall > 0))
    precondition(run.events.map(\.event) == [.newTrack])
}

// Short hiccups, each too small to be a seek, add up. The widget is corrected, also while the app is off screen.
for isOnScreen in [true, false] {
    let hiccups = stride(from: 20.0, to: 150, by: 30)
    let run = follow(seconds: 180, isOnScreen: isOnScreen) { time in hiccups.reduce(time) { $0 - min(max(0, time - $1), 0.8) } }
    precondition(abs(run.copy.position(at: start.addingTimeInterval(180)) - 176) <= PlaybackClock.seekThreshold)
    precondition(run.events.map(\.event) == [.newTrack] && run.corrections <= 4)
}

// Every line is noticed the moment it is due, with few checks in between.
let lines = Array(stride(from: 2.3, to: 180, by: 3.1))
for isOnScreen in [true, false] {
    let run = follow(seconds: 180, lines: lines, isOnScreen: isOnScreen) { $0 }
    for line in lines { precondition(run.checks.contains { $0 >= line && $0 < line + 0.02 }) }
    precondition(run.checks.count < 3 * (isOnScreen ? 145 : 85))
}

// A pause and a resume, on screen and on a locked phone. Each is noticed once, and soon.
for (isOnScreen, late) in [(true, 0.6), (false, 3.1)] {
    let run = follow(seconds: 90, isOnScreen: isOnScreen, isPlaying: { $0 < 40.2 || $0 >= 60.3 }) {
        $0 < 40.2 ? $0 : max(40.2, $0 - 20.1)
    }
    precondition(run.events.map(\.event) == [.newTrack, .paused, .resumed])
    precondition(run.events[1].time - 40.2 < late && run.events[2].time - 60.3 < 2.1)
}

// The phone locks and the position freezes while the music plays on: the clock runs on by itself.
let locked = follow(seconds: 60, isOnScreen: false, isPlaying: { _ in false }) { _ in 5 }
precondition(locked.events.map(\.event) == [.newTrack])
precondition(abs(locked.clock.position(at: start.addingTimeInterval(60)) - 65) < 0.01)

// Started from Control Center on an unlocked phone. Paused music stays paused until it plays, and a wrong
// "paused" is put right as soon as the position moves.
let waiting = follow(seconds: 60, isOnScreen: false, isLocked: false, isPlaying: { $0 >= 40 }) { 30 + max(0, $0 - 40) }
precondition(waiting.events.map(\.event) == [.newTrack, .resumed] && waiting.events[1].time < 42.1)
let mistaken = follow(seconds: 60, isOnScreen: false, isLocked: false, isPlaying: { _ in false }) { $0 }
precondition(mistaken.events.map(\.event) == [.newTrack, .resumed] && mistaken.events[1].time < 2.1)

// Buffering just before a line doesn't keep the phone busy.
let buffering = follow(seconds: 20, lines: [5]) { $0 < 4 ? $0 : 4.999 }
precondition(buffering.checks.count < 20 * 20)

// A skip and the next song, on a locked phone.
let skipped = follow(seconds: 60, isOnScreen: false, track: { $0 < 40.4 ? "song" : "next" }) {
    $0 < 20.4 ? $0 : $0 < 40.4 ? $0 + 30 : $0 - 40.4
}
precondition(skipped.events.map(\.event) == [.newTrack, .seek, .newTrack])
precondition(skipped.events[1].time < 21.5 && skipped.events[2].time < 41.5)

// A song that runs past its listed length is not one seek after another.
precondition(follow(seconds: 40, duration: 20) { $0 }.events.map(\.event) == [.newTrack])

// Versions to choose from: the closest first, no copy of the same text, and none without synced lyrics.
func track(_ id: Int?, _ duration: Double, _ lyrics: String?, artist: String = "Artist") -> LRCLIBTrack {
    LRCLIBTrack(id: id, trackName: "Song", artistName: artist, duration: duration, syncedLyrics: lyrics)
}
let versions = SongMatcher.versions([
    track(1, 190, "[00:01]live"), track(2, 180, "[00:01]cover", artist: "Somebody"), track(3, 181, "[00:00]\n[00:01]studio"),
    track(4, 182, "[00:00]\n[00:01]studio"), track(5, 180, nil), track(6, 180, ""), track(nil, 180, "[00:01]no number"),
], for: SongQuery(title: "Song", artist: "Artist", album: "", duration: 180))
// 10 s off weighs as much as another artist, so those two may come in either order.
precondition(versions.first == LyricsVersion(id: 3, album: "", duration: 181, firstLine: "studio"))
precondition(Set(versions.map(\.id)) == [1, 2, 3] && versions.count == 3)

// A gap counts down to the next line, from dates that stay the same however often they are asked for.
var solo = LyricsSnapshot(status: .synced, cues: CueBuilder.cues(from: LRCParser.parse("[00:10]one\n[00:14]\n[00:30]two\n[00:34]")),
                          duration: 60, anchorPosition: 5, anchorDate: start, isPlaying: true, delay: 0.5)
func soloFrame(_ position: Double) -> LyricsFrame { solo.frame(at: position, date: start.addingTimeInterval(position - 5)) }
precondition(soloFrame(16).countdown == start.addingTimeInterval(9.5)...start.addingTimeInterval(25.5))
precondition(soloFrame(16).countdown == soloFrame(29).countdown && soloFrame(16).current == "♪" && soloFrame(16).next == "two")
precondition(soloFrame(2).countdown?.upperBound == start.addingTimeInterval(5.5)) // the intro
precondition(soloFrame(12).countdown == nil && soloFrame(40).countdown == nil) // a line, and nothing left to sing
solo.isPlaying = false
precondition(soloFrame(16).countdown == nil)

// Paused for longer than the app waits, or past the end without a word from the app: offer to start it.
let paused = solo.timeline(from: start).frames
precondition(paused.map(\.isStopped) == [false, true] && paused[1].date > start.addingTimeInterval(LyricsSnapshot.idleLimit))
solo.isPlaying = true
precondition(solo.timeline(from: start.addingTimeInterval(70)).frames.map(\.isStopped) == [true])
precondition(LyricsSnapshot().timeline(from: start).frames.map(\.isStopped) == [true])

// The second line falls back to the next lyric when a line has no translation.
solo.secondLine = .translation
solo.cues[0].translation = "satu"
precondition(soloFrame(12).next == "satu" && soloFrame(12).after.map(\.text) == ["two"] && soloFrame(16).next == "two")
precondition(soloFrame(31).before?.text == "one" && soloFrame(31).next == "")

// Lyrics saved by an earlier version can still be read.
let old = try! JSONDecoder().decode(LyricsResult.self, from: Data(#"{"status":"synced","cues":[{"start":1,"text":"a"}],"id":3}"#.utf8))
precondition(old == LyricsResult(status: .synced, cues: [LyricCue(start: 1, text: "a")], id: 3))

// The person's own lyrics: headings and blanks go, and times survive being written and read again.
precondition(LRCParser.words(in: "[Verse 1]\n one \n\ntwo [x2]\r\n[Chorus]\nthree") == ["one", "two [x2]", "three"])
let tapped = [LyricLine(time: 0, text: "one"), LyricLine(time: 59.996, text: ""), LyricLine(time: 754.32, text: "[two] three")]
precondition(LRCParser.text(from: tapped) == "[00:00.00]one\n[01:00.00]\n[12:34.32][two] three")
precondition(LRCParser.parse(LRCParser.text(from: tapped)).map(\.text) == tapped.map(\.text))

// Korean, Japanese and Chinese in Latin letters.
precondition(Pronunciation.of(["사랑해 널", "빨리 baby", "", "stay"]) == ["saranghae neol", "ppalli baby", nil, nil])
precondition(Pronunciation.of(["今日は何を歌おうか", "東京"]) == ["kyou wa nan o utaou ka", "toukyou"])
precondition(Pronunciation.of(["月亮代表我的心", "你好\nbaby"]) == ["yuèliàng dàibiǎo wǒ de xīn", "nǐhǎo\nbaby"])
precondition(Pronunciation.of(["故事\nGu shi", "你好\nNi hao"]) == [nil, nil]) // brings its own

// White text on the album cover's color, and the fainter second line, are easy to read over any cover (4.5 : 1).
func luminance(_ rgb: [Double]) -> Double {
    zip(rgb.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }, [0.2126, 0.7152, 0.0722]).reduce(0) { $0 + $1.0 * $1.1 }
}
for hue in stride(from: 0.0, through: 1, by: 0.01) {
    for saturation in stride(from: 0.0, through: 1, by: 0.1) {
        let color = CoverTint(hue: hue, saturation: saturation).strong
        let second = color.map { 0.82 + 0.18 * $0 }
        precondition((luminance(second) + 0.05) / (luminance(color) + 0.05) >= 4.5, "hue \(hue), saturation \(saturation)")
    }
}

// Everybody Sings: who sings each line. "E" is everybody and "." nobody.
func singers(_ lyrics: [String]) -> String {
    Singer.of(lyrics).map { [.first: "1", .second: "2", .everybody: "E"][$0] ?? "." }.joined()
}
func cueTexts(_ lines: [String], every seconds: Double, from first: Double = 0) -> [String] {
    CueBuilder.cues(from: lines.enumerated().map { LyricLine(time: first + Double($0) * seconds, text: $1) }).map(\.text)
}
let refrain = ["Rasa sayang, hey!", "Rasa sayang-sayang, hey!", "Hey, lihat nona jauh", "Rasa sayang-sayang, hey!"]
let folkSong = refrain + ["Buah cempedak", "di luar pagar", "Ambil galah"] + refrain + ["Pulau Pandan", "", "jauh ke tengah", "Gunung Daik"] + refrain
// Two cues each. A chorus or a gap ends a turn, and the next singer goes on after it.
precondition(singers(folkSong) == "EEEE112EEEE1.22EEEE")
// Capitals and punctuation differ, and there are no spaces between words.
precondition(singers(["港の明かり、灯る", "君が歌う", "遠い船", "波の音", "港の明かり 灯る!", "君が歌う。", "帰り道"]) == "EE11EE2")
precondition(singers(["Come HOME", "sing it", "a", "b", "c", "come home,", "“Sing it”"]) == "EE112EE")
// Cues join two lines, and not the same two each time: here the second chorus starts in the middle of a cue.
let fast = cueTexts(refrain + ["one", "two", "three", "four", "five"] + refrain + ["six", "seven", "eight"], every: 1.5)
precondition(fast[0].hasSuffix(refrain[1]) && fast[4].hasSuffix(refrain[0]) && singers(fast) == "EE11EEE2", "\(fast)")
// Lines that bring a translation, at the same time.
precondition(singers(["a\nx", "b\ny", "c\nz", "d\nw", "e\nv", "a\nx", "b\ny"]) == "EE112EE")
// One new line inside a chorus is still the chorus. One line of it alone is not, and neither is a line said over and over.
precondition(singers(["a", "b", "new", "c", "d", "1", "2", "3", "4", "a", "b", "c", "d", "5", "6", "a", "7"]) == "EEEEE1122EEEE1122")
// A call and its answer, all the way through.
precondition(singers(["1", "a", "b", "2", "a", "b", "3", "a", "b", "4", "a", "b"]) == "1EE2EE1EE2EE")
precondition(singers(["a", "b", "c", "la", "la", "la", "d"]) == "1122112")
// Nothing comes back, or nearly everything does.
precondition(singers(["a", "b", "c", "d", "e"]) == "11221" && singers(["a", "b", "a", "b", "a", "b", "c"]) == "1122112")
// Notes are no words, and there may be no lyrics at all.
precondition(singers(["♪", "a", "♪", "b", "...", ""]) == ".1.2.." && singers([]) == "")

// The card and the widget name the next singer beforehand, but not on a translation, which is no new line.
var karaoke = LyricsSnapshot(status: .synced, cues: zip(folkSong, Singer.of(folkSong)).enumerated().map {
    LyricCue(start: Double($0) * 5, text: $1.0, singer: $1.1)
}, duration: 100, anchorDate: start, isPlaying: true)
func karaokeFrame(_ line: Int) -> LyricsFrame { karaoke.frame(at: Double(line) * 5 + 1, date: start) }
precondition(karaokeFrame(3).singer == .everybody && karaokeFrame(3).nextSinger == .first)
precondition(karaokeFrame(5).singer == .first && karaokeFrame(5).nextSinger == .second)
precondition(karaokeFrame(12).singer == nil && karaokeFrame(12).nextSinger == .second) // the gap
precondition(karaoke.timeline(from: start).frames.map(\.singer) == karaoke.cues.map(\.singer))
karaoke.secondLine = .translation
karaoke.cues[3].translation = "Oh, how I love"
precondition(karaokeFrame(3).singer == .everybody && karaokeFrame(3).nextSinger == nil && karaokeFrame(5).nextSinger == .second)
// It survives the way to the widget, and what an earlier version stored has nobody named.
precondition(try! JSONDecoder().decode(LyricsSnapshot.self, from: JSONEncoder().encode(karaoke)) == karaoke)
precondition(old.cues[0].singer == nil)

// The trip recap.
struct Drive {
    var log = TripLog(), time = 0.0

    mutating func check(_ title: String, _ position: Double, isPlaying: Bool = true) {
        _ = log.follow(Trip.Play(title: title, artist: "Artist"), at: position, isPlaying: isPlaying, date: start + time)
    }
    /// Checks as often as the app does.
    mutating func play(_ title: String, from position: Double = 0, for seconds: Double, step: Double = 1.7) {
        for passed in stride(from: 0, to: seconds, by: step) { check(title, position + passed); time += min(step, seconds - passed) }
        check(title, position + seconds)
    }
    var plays: [String] { log.trip?.plays.map(\.title) ?? [] }
    var seconds: Double { log.trip?.seconds ?? 0 }
}
func isNear(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.01 }

// Skipped songs don't count, and nothing is there before the first one that does.
var trip = Drive()
trip.play("skipped", for: 25)
precondition(trip.log.trip == nil)
trip.play("one", for: 29)
precondition(trip.log.trip == nil)
trip.play("two", for: 40)
precondition(trip.plays == ["two"] && isNear(trip.seconds, 40))
// On repeat, and played again: both count again.
trip.play("two", for: 200)
trip.play("two", for: 200)
trip.play("one", for: 100)
trip.play("two", for: 31)
precondition(trip.plays == ["two", "two", "two", "one", "two"] && isNear(trip.seconds, 571))
precondition(trip.log.trip!.topPlays.count == 4 && trip.log.trip!.topPlays[0].title == "two")

// A pause is no listening, nor is a jump inside a song, in either direction.
trip = Drive()
trip.play("one", for: 20)
for _ in 0..<600 { trip.check("one", 20, isPlaying: false); trip.time += 2 }
precondition(trip.log.trip == nil)
trip.play("one", from: 20, for: 5)
trip.play("one", from: 150, for: 10)
trip.play("one", from: 60, for: 10)
precondition(trip.plays == ["one"] && isNear(trip.seconds, 45))

// Three hours of songs, checked at uneven times.
trip = Drive()
for song in 0..<54 { trip.play("song \(song % 50)", for: 200, step: 0.3 + Double(song % 4) * 0.55) }
precondition(trip.plays.count == 54 && isNear(trip.seconds, 10800))
precondition(trip.log.trip!.topPlays.count == 2)

// A stop: under 30 minutes it stays one trip, also when the same song goes on. After that, the old trip is
// replaced only when a song counts.
trip.log.pause()
trip.time += 29 * 60
trip.play("song 3", from: 199, for: 100)
precondition(trip.plays.count == 54)
trip.log.pause()
trip.time += 31 * 60
trip.play("new", for: 20)
trip.log.pause()
trip.time += 24 * 3600
trip.play("new", for: 28)
precondition(trip.plays.count == 54 && trip.log.isOver)
trip.play("newer", for: 35)
precondition(trip.plays == ["newer"] && !trip.log.isOver && isNear(trip.seconds, 35))

// Connected all the time, but nothing plays for an hour: still one trip.
for _ in 0..<1800 { _ = trip.log.follow(nil, at: 0, isPlaying: false, date: start + trip.time); trip.time += 2 }
trip.play("later", for: 35)
precondition(trip.plays == ["newer", "later"])

// The connection is gone for a moment, or a call comes in. The song isn't counted twice, and the time isn't listening.
trip.log.pause()
trip.time += 300
trip.play("later", from: 33, for: 30)
// Out of the car the song may play on, but not as part of the trip.
trip.log.pause()
trip.time += 60
trip.play("later", from: 123, for: 30)
precondition(trip.plays == ["newer", "later"] && isNear(trip.seconds, 130))

// iOS quits the app: a copy that was stored up to a minute ago goes on, also in the middle of a song.
let stored = try! JSONEncoder().encode(trip.log)
trip.time += 50
trip.log = try! JSONDecoder().decode(TripLog.self, from: stored)
trip.play("later", from: 153 + 50, for: 20)
precondition(trip.plays == ["newer", "later"] && isNear(trip.seconds, 200))
// Quit for longer: the songs in between are unknown, and only the time of this one is sure.
trip.log = try! JSONDecoder().decode(TripLog.self, from: try! JSONEncoder().encode(trip.log))
trip.time += 25 * 60
trip.play("last", from: 40, for: 5)
precondition(trip.plays == ["newer", "later", "last"] && isNear(trip.seconds, 245))

// iOS stops the app on a locked phone, again and again, and the music stopped too: that isn't hours of listening.
for _ in 0..<12 { trip.time += 25 * 60; trip.check("last", 45) }
precondition(isNear(trip.seconds, 245) && trip.plays.count == 3)

// The app runs on, but Apple Music's position is frozen on the locked phone, and the queue ends with this song.
trip = Drive()
for second in 0..<3600 {
    trip.time = Double(second)
    let isPastEnd = locked.clock.isPastEnd(at: start + trip.time) // began at 5 s, of 200
    trip.check("frozen", 5, isPlaying: locked.clock.isPlaying && !isPastEnd)
}
precondition(trip.plays == ["frozen"] && isNear(trip.seconds, 197))

// Most played: as many plays, then the longer time. With no song played twice, the longest.
func top(_ plays: [(String, Double)]) -> (String, Int) {
    let top = Trip(date: start, plays: plays.map { Trip.Play(title: $0.0, artist: "", seconds: $0.1) }).topPlays
    return (top[0].title, top.count)
}
precondition(top([("a", 300), ("b", 40), ("c", 50), ("b", 40), ("c", 50)]) == ("c", 2))
precondition(top([("a", 40), ("b", 300), ("c", 50)]) == ("b", 1))

// The history. `save` does what the app does: the file first, then the log.
let folder = FileManager.default.temporaryDirectory.appending(path: "senandung-tests-\(UUID().uuidString)")
let file = folder.appending(path: "Trips.json")
struct Car {
    var drive = Drive(), history = TripHistory(file: file), stored = Data()

    mutating func save(isQuitBeforeLog: Bool = false) {
        history.take(from: &drive.log)
        if !isQuitBeforeLog { stored = try! JSONEncoder().encode(drive.log) }
    }
    mutating func openAgain() {
        drive.log = try! JSONDecoder().decode(TripLog.self, from: stored)
        history = TripHistory(file: file)
    }
    /// A drive with one song, 40 minutes after the one before.
    mutating func go(_ title: String) {
        drive.log.pause()
        drive.time += 40 * 60
        drive.play(title, for: 35)
    }
    mutating func delete(_ titles: String...) {
        history.delete(Set(trips.filter { titles.contains($0.plays[0].title) }.map(\.id)), from: &drive.log)
        save()
    }
    var trips: [Trip] { history.all(with: drive.log) }
    var titles: [String] { trips.map(\.plays[0].title) }
}
func written() -> [String] { try! JSONDecoder().decode([Trip].self, from: Data(contentsOf: file)).map(\.plays[0].title) }

// The last trip stays in the log, and each one before it moves into the file, also when iOS quits the app in between.
var car = Car()
precondition(car.trips.isEmpty)
for title in ["a", "b", "c"] { car.go(title); car.save() }
precondition(car.titles == ["a", "b", "c"] && written() == ["a", "b"] && car.drive.log.past == nil)
let trips = car.trips
car.openAgain()
precondition(car.trips == trips && Set(trips.map(\.id)).count == 3)
// The file is written only when a trip moves.
try! FileManager.default.removeItem(at: file)
car.drive.play("c", from: 35, for: 100)
car.save()
precondition(!FileManager.default.fileExists(atPath: file.path) && car.titles == ["a", "b", "c"])
// Quit before the log was stored: "c" is in both, and shows once, also after it has moved again.
car.go("d")
car.save(isQuitBeforeLog: true)
precondition(written() == ["a", "b", "c"])
car.openAgain()
precondition(car.titles == ["a", "b", "c"])
car.go("e")
car.save()
precondition(car.titles == ["a", "b", "c", "e"] && written() == ["a", "b", "c"])
// The same, and then "e" is deleted while it is in both.
car.go("f")
car.save(isQuitBeforeLog: true)
car.openAgain()
car.delete("e")
car.openAgain()
precondition(car.titles == ["a", "b", "c"] && written() == ["a", "b", "c"])

// Deleted: an old one, then the newest, right after the drive. The drive goes on as another trip, with the same song.
car.go("g")
car.save()
car.delete("b")
precondition(car.titles == ["a", "c", "g"] && !car.drive.log.isOver)
car.drive.log.pause()
car.delete("g")
precondition(car.titles == ["a", "c"] && car.drive.log.isOver)
let deletedAt = car.drive.time
car.drive.time += 5
car.drive.play("g", from: 40, for: 29)
car.save()
precondition(car.titles == ["a", "c"])
car.drive.play("g", from: 69, for: 11)
car.drive.play("h", for: 60)
car.save()
precondition(car.titles == ["a", "c", "g"] && car.drive.plays == ["g", "h"] && isNear(car.drive.seconds, 100))
precondition(car.trips.last!.date > start + deletedAt)
// Deleted after iOS quit the app in the middle of the drive: what played before doesn't count.
car.openAgain()
car.delete("g")
car.drive.time += 20
car.drive.play("h", from: 80, for: 20)
precondition(car.titles == ["a", "c"])
// All of them.
car.delete("a", "c")
car.openAgain()
precondition(car.trips.isEmpty && written().isEmpty)
car.go("i")
car.save()
precondition(car.titles == ["i"])

// A file that can't be read stays as it is. The trips wait in the log, where they can be deleted too.
let unreadable = Data("[{\"date\":1,".utf8)
try! unreadable.write(to: file)
car.openAgain()
for title in ["j", "x"] { car.go(title); car.save() }
car.delete("x")
precondition(car.titles == ["i", "j"])
car.go("k")
car.save()
car.delete("j")
car.openAgain()
precondition(car.titles == ["i", "k"] && (try! Data(contentsOf: file)) == unreadable)
// Once it can be read again, they join the others.
try! JSONEncoder().encode([trips[0]]).write(to: file)
car.openAgain()
precondition(car.titles == ["a", "i", "k"])
car.save()
precondition(car.titles == ["a", "i", "k"] && written() == ["a", "i"] && car.drive.log.past == nil)
// No space: the log keeps what the file didn't get.
try! FileManager.default.removeItem(at: folder)
try! Data().write(to: folder) // a file in the place of the folder
car.go("l")
car.save()
precondition(car.titles == ["a", "i", "k", "l"] && car.drive.log.past?.count == 1)
try! FileManager.default.removeItem(at: folder)
car.save()
precondition(written() == ["a", "i", "k"] && car.drive.log.past == nil)
try! FileManager.default.removeItem(at: folder)

// What v1.0 stored, letter for letter. The trip is still there, and it goes on.
let v1 = #"{"trip":{"plays":[{"seconds":42,"artist":"Lagu Rakyat","title":"Rasa Sayang","tint":{"hue":0.55,"saturation":0.4}},{"seconds":36,"title":"Dayung Sampan","artist":"Lagu Rakyat"}],"date":800000030.123456},"position":36,"isOver":false,"play":{"artist":"Lagu Rakyat","seconds":36,"title":"Dayung Sampan"},"isPlaying":false,"date":800000078.123456}"#
car = Car()
car.stored = Data(v1.utf8)
car.openAgain()
precondition(car.trips.count == 1 && car.drive.plays == ["Rasa Sayang", "Dayung Sampan"] && isNear(car.drive.seconds, 78))
precondition(car.trips[0].date == Date(timeIntervalSinceReferenceDate: 800_000_030.123456))
car.drive.time = 800_000_100
car.drive.play("Burung Kakak Tua", for: 40)
precondition(car.drive.plays == ["Rasa Sayang", "Dayung Sampan", "Burung Kakak Tua"])

// Finish the Line: which words are left out, and until when. Every line lasts `every` seconds.
func blanked(_ lines: [String], every seconds: Double = 5) -> [LyricCue] {
    var cues = lines.enumerated().map { LyricCue(start: Double($0) * seconds, text: $1) }
    for (index, blank) in Blank.of(cues, duration: Double(lines.count) * seconds).enumerated() { cues[index].blank = blank }
    return cues
}
func word(_ line: String) -> String? { blanked([line])[0].blank?.word }
let shanty = ["Lampu jeti menyala", "Kau lambai dari seberang", "Angin membawa lagu lama", "Yang kita hafal separuh saja",
              "Aku senandung perlahan", "Biar malam ikut menyanyi", "Kapal pulang ke pelabuhan", "Ombak memeluk pantai"]
// Every third line at most, also when the lines between are no lyrics.
precondition(blanked(shanty).map { $0.blank?.word } == ["menyala", nil, nil, "saja", nil, nil, "pelabuhan", nil])
precondition(blanked([shanty[0], "", "", shanty[1], shanty[2], shanty[3]]).map { $0.blank != nil } == [true, false, false, false, false, true])
precondition(blanked(shanty) == blanked(shanty))
// What comes after the word stays. A hyphen makes one word of two.
precondition(word("“Sing it loud!”") == "loud" && word("wait for tomorrow…") == "tomorrow" && word("Kita naik kapal-kapal,") == "kapal-kapal")
precondition(word("don't be a rock'n'roller (yeah)") == "yeah" && word("Песня у моря") == "моря")
// One word, a number, or no word that is fun to shout.
precondition(["Senandung", "Back in 1999", "Sing la la", "Sing lalala", "Sing oh-oh-oh", "Come to me", "♪", ""].allSatisfy { word($0) == nil })
// No spaces between the words, and only the ending of a verb.
precondition(word("港の明かりが聞こえる") == "聞こえる" && word("你在对岸向我挥手") == "挥手" && word("우리 함께 노래해요") == "노래해요" && word("空はとても青かった") == nil)
// Too short to sing, read and shout, and too much for the card.
precondition(blanked(shanty, every: 3.9).allSatisfy { $0.blank == nil } && blanked(shanty, every: 4)[0].blank != nil)
// The word can be read in the same line, or in one that is on show at the same time.
precondition(word("Seberang ke seberang") == nil)
precondition(blanked(["Lampu di pelabuhan", "x", "y", "z", "Kapal di Pelabuhan"])[0].blank == nil)
// Two lines are two lyrics, unless one of them, or nearly every one, is a translation. Three always bring one.
precondition(word("Dengar saja\nsampai lampu padam") == nil)
precondition(blanked(["Dengar saja\nsampai lampu padam"] + shanty)[0].blank?.word == "padam")
precondition(blanked(["歌を歌おう\nLet's sing along"] + shanty)[0].blank == nil && blanked(["a b\nc d\nsing together"] + shanty)[0].blank == nil)
// The word appears once it has been sung: at the song's usual pace, not after the whole break, and at least
// 1.2 s before the line ends.
var ballad = blanked(shanty)
precondition(ballad.allSatisfy { cue in cue.blank.map { $0.until - cue.start > 2.79 && cue.start + 5 - $0.until > 1.19 } ?? true })
for index in 1..<ballad.count { ballad[index].start += 20 }
precondition((2.79...6).contains(Blank.of(ballad, duration: 60)[0]!.until))
precondition(Blank.of([], duration: 0).isEmpty && Blank.of([LyricCue(start: 5, text: "Lampu jeti menyala")], duration: 0) == [nil])

// The card and the widget: the word is missing until its moment, and comes with a frame of its own.
var game = LyricsSnapshot(status: .synced, cues: blanked(shanty), duration: 40, anchorDate: start, isPlaying: true, delay: 0.5)
func gameFrame(_ position: Double) -> LyricsFrame { game.frame(at: position + 0.5, date: start) }
let due = game.cues[3].blank!.until
precondition(gameFrame(15).missing == "saja" && gameFrame(due - 0.01).missing == "saja" && gameFrame(due).missing == "" && gameFrame(19).missing == "")
precondition(gameFrame(12).missing == nil && gameFrame(12).nextMissing == "saja" && gameFrame(17).nextMissing == nil)
let round = game.timeline(from: start)
precondition(round.frames.count == 1 + 8 + 3 && zip(round.frames, round.frames.dropFirst()).allSatisfy { $0.date < $1.date })
// A word that appears is no new line, so nothing is pushed.
for (one, other) in zip(round.frames, round.frames.dropFirst()) where !(one.missing ?? "").isEmpty {
    precondition(other.missing == "" && other.current == one.current && other.next == one.next)
}
let short = game.timeline(from: start, limit: 3) // the first line before its delay, the line, its word
precondition(short.frames.map(\.missing) == [nil, "menyala", ""] && short.reload == start + 5.5)
// iOS skips frames of a widget that are too short, so the word comes a little earlier there. Also when the
// widget asks again just then.
precondition(zip(round.frames, round.frames.dropFirst()).dropFirst().allSatisfy { $1.date.timeIntervalSince($0.date) > 1.99 })
for late in [-1, -0.79, -0.1, 0.1] {
    let frames = game.timeline(from: start + due + 0.5 + late).frames
    precondition(frames[0].missing == (late < -0.8 ? "saja" : "") && frames[late < -0.8 ? 1 : 0].missing == "" && frames[0].current == shanty[3])
}
// Paused in the middle, it stays missing.
game.isPlaying = false
game.anchorPosition = 16
precondition(game.timeline(from: start).frames[0].missing == "saja")
// A translation would give it away, and comes together with the word.
game.secondLine = .translation
game.cues[3].translation = "That we half know by heart"
precondition(gameFrame(16).nextMissing == gameFrame(16).next && gameFrame(19).nextMissing == nil && gameFrame(19).next == "That we half know by heart")
precondition("Rasa sayang, hey!".spoken(without: "hey") == "Rasa sayang, blank!" && "art of the heart".spoken(without: nil) == "art of the heart")
precondition("Hear the ear".spoken(without: "ear") == "Hear the blank")
// It survives the way to the widget, and works on the same cues as Everybody Sings.
for (index, singer) in Singer.of(game.cues.map(\.text)).enumerated() { game.cues[index].singer = singer }
precondition(Blank.of(game.cues, duration: 40) == game.cues.map(\.blank) && gameFrame(16).singer == .second)
precondition(try! JSONDecoder().decode(LyricsSnapshot.self, from: JSONEncoder().encode(game)) == game && old.cues[0].blank == nil)

/// Stands in for LRCLIB's server. Some titles get trouble, "busy" and "closed" only the first time.
final class FakeLRCLIB: URLProtocol {
    typealias Request = (title: String, agent: String?, start: ContinuousClock.Instant, end: ContinuousClock.Instant?)
    static let queue = DispatchQueue(label: "FakeLRCLIB")
    static var log: [Request] = []
    static var requests: [Request] { queue.sync { log } }
    static func gets(_ title: String) async { while !requests.contains(where: { $0.title == title }) { try? await Task.sleep(for: .milliseconds(5)) } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let title = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems![0].value!
        Self.queue.sync {
            let isFirst = !Self.log.contains { $0.title == title }, index = Self.log.count
            Self.log.append((title, request.value(forHTTPHeaderField: "User-Agent"), .now, nil))
            if title == "silent" { return }
            Self.queue.asyncAfter(deadline: .now() + 0.1) { [self] in
                Self.log[index].end = .now
                if title == "lost" { return client!.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost)) }
                let (code, headers) = !isFirst ? (200, [:]) : title == "busy" ? (429, ["Retry-After": "1"])
                    : title == "closed" ? (503, ["Retry-After": "1000"]) : (200, [:])
                client!.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: headers)!,
                                    cacheStoragePolicy: .notAllowed)
                client!.urlProtocol(self, didLoad: Data((code == 200 ? #"{"id":1,"syncedLyrics":"[00:01]a"}"# : "no JSON").utf8))
                client!.urlProtocolDidFinishLoading(self)
            }
        }
    }
}
DispatchQueue.global().asyncAfter(deadline: .now() + 15) { fatalError("A request waits for too long") }

// The service saves lyrics. Not in the home folder of whoever runs this.
let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
setenv("CFFIXED_USER_HOME", home.path, 1)
precondition(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].path.hasPrefix(home.path))
let network = URLSessionConfiguration.ephemeral
network.protocolClasses = [FakeLRCLIB.self]
func named(_ title: String) -> SongQuery { SongQuery(title: title, artist: "Artist", album: "", duration: 180) }

// LRCLIB asks for a break. The song that asked gets its lyrics after that, and the next one waits as well.
var service = LyricsService(configuration: network)
let refused = Task { [service] in await service.lyrics(for: named("busy")).status }
await FakeLRCLIB.gets("busy")
let next = await service.lyrics(for: named("next")).status
precondition(next == .synced)

// Neither a lost connection nor a cancelled request, sent or not, is in the way of the next one.
let lost = try? await service.versions(of: named("lost"))
precondition(lost == nil)
let silent = Task { [service] in try await service.versions(of: named("silent")) }
await FakeLRCLIB.gets("silent")
let unsent = Task { [service] in try await service.versions(of: named("unsent")) }
try await Task.sleep(for: .milliseconds(50))
unsent.cancel()
silent.cancel()

// The song that plays doesn't wait for a playlist, only for what is ahead of it.
let playlist = Task { [service] in for index in 0..<3 { _ = await service.lyrics(for: named("list \(index)")) } }
await FakeLRCLIB.gets("list 0")
let playing = await service.lyrics(for: named("playing")).status
precondition(playing == .synced)
await playlist.value
let afterwards = await refused.value
precondition(afterwards == .synced)

// One at a time, with a pause in between.
let requests = FakeLRCLIB.requests, titles = requests.map(\.title)
precondition(titles.prefix { $0 != "playing" }.filter { $0.hasPrefix("list") }.count <= 2 && !titles.contains("unsent"))
for (one, other) in zip(requests, requests.dropFirst()) {
    // Cancelled before it ended.
    guard let end = one.end else { continue }
    precondition(other.start - end >= (one.title == "busy" && other.title == "next" ? .seconds(1) : .milliseconds(200)))
}
precondition(requests.allSatisfy { $0.agent == "Senandung v1.0 (https://github.com/p1sangmas/Senandung)" })

// A long break: the song says so at once, and so does one that was waiting. Nothing is sent, and saved lyrics still show.
service = LyricsService(configuration: network)
let closed = Task { [service] in await service.lyrics(for: named("closed")).status }
await FakeLRCLIB.gets("closed")
let (waited, closedStatus) = (await service.lyrics(for: named("waited")).status, await closed.value)
let saved = await service.lyrics(for: named("playing")).status
precondition(closedStatus == .offline && waited == .offline && saved == .synced)
// A playlist has more patience, until the person taps Stop.
let patient = Task { [service] in
    _ = await service.lyrics(for: named("patient"), patience: .seconds(2000))
    return Task.isCancelled
}
try await Task.sleep(for: .milliseconds(200))
patient.cancel()
let wasPatient = await patient.value
precondition(wasPatient && FakeLRCLIB.requests.count == requests.count + 1)
try? FileManager.default.removeItem(at: home)

print("All checks passed")
