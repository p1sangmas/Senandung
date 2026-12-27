//  LyricsEngine.swift
//  Follows Apple Music, loads lyrics for each song, and feeds the Live Activity and the widget.

import AVFoundation
import Combine
import MediaPlayer
import SwiftUI
import Translation
import UIKit
import WidgetKit

/// Where the sound goes. Each keeps its own delay, because the sound takes longer to reach some of them.
enum AudioOutput: String, CaseIterable {
    case speaker = "Speaker", wired = "Wired", bluetooth = "Bluetooth", airPlay = "AirPlay", carPlay = "CarPlay"

    var usualDelay: Double {
        switch self {
        case .speaker, .wired: return 0
        case .bluetooth: return 0.2
        case .airPlay, .carPlay: return 0.5
        }
    }
}

/// Something the person has to fix.
enum LyricsProblem {
    case noMusicAccess, noLiveActivities, noCard

    var message: String {
        switch self {
        case .noMusicAccess: return "Senandung can't see what's playing. Allow Media & Apple Music."
        case .noLiveActivities: return "Live Activities are off, so the lyrics card can't show on the Lock Screen or in CarPlay."
        case .noCard: return "iOS didn't start the lyrics card. Open Senandung and turn lyrics off and on."
        }
    }

    var isFixedInSettings: Bool { self != .noCard }
}

@MainActor
final class LyricsEngine: ObservableObject {
    static let shared = LyricsEngine()

    @Published private(set) var isRunning = false
    @Published private(set) var isCardRunning = false
    @Published private(set) var snapshot = LyricsSnapshot()
    @Published private(set) var cueIndex: Int?
    /// The word that the line being sung still leaves out.
    @Published private(set) var missing: Blank?
    @Published var problem: LyricsProblem?
    @Published private(set) var output = AudioOutput.speaker
    @Published private(set) var delays: [AudioOutput: Double] = [:]
    /// Added to the output's delay, for lyrics that somebody timed badly.
    @Published private(set) var songDelay = 0.0
    /// The LRCLIB entry on show, or `LyricsVersion.off`.
    @Published private(set) var versionID: Int?
    @Published private(set) var cover: UIImage?
    /// For the app's screen, when iOS has to ask before it can translate.
    @Published var translationRequest: TranslationSession.Configuration?
    @Published var translationProblem: String?
    /// Off screen nobody would see it.
    var isTranslationPostponed = false
    /// The person is tapping along to a song, which has no lyrics yet.
    @Published var isTiming = false
    /// The drives with CarPlay, the last one at the end. That one is up to a minute behind while it goes on.
    @Published private(set) var trips: [Trip] = []
    var trip: Trip? { trips.last }

    @Published var detectsPauseWhenLocked: Bool {
        didSet {
            defaults.set(detectsPauseWhenLocked, forKey: "detectsPause")
            clock.detectsPauseWhenLocked = detectsPauseWhenLocked
        }
    }
    /// A language, or "" for none.
    @Published var translateTo: String {
        didSet {
            defaults.set(translateTo, forKey: "translateTo")
            loadExtras()
        }
    }
    @Published var showsPronunciation: Bool {
        didSet {
            defaults.set(showsPronunciation, forKey: "showsPronunciation")
            loadExtras()
        }
    }
    /// On the card and the widget, which have no room for everything.
    @Published var secondLine: SecondLine {
        didSet {
            defaults.set(secondLine.rawValue, forKey: "secondLine")
            snapshot.secondLine = secondLine
            guard isRunning else { return }
            scheduleWidgetReload(after: 0.5)
            render()
        }
    }

    /// Group karaoke: every line says who sings it.
    @Published var everybodySings: Bool {
        didSet {
            defaults.set(everybodySings, forKey: "everybodySings")
            assignSingers()
            if isRunning { scheduleWidgetReload(after: 0.5) }
        }
    }

    /// A game: some lines leave out their last word, for everybody to shout.
    @Published var finishTheLine: Bool {
        didSet {
            defaults.set(finishTheLine, forKey: "finishTheLine")
            assignBlanks()
            if isRunning { scheduleWidgetReload(after: 0.5) }
        }
    }

    private let defaults = UserDefaults.standard
    private let player = MPMusicPlayerController.systemMusicPlayer
    let service = LyricsService()
    private(set) lazy var saver = PlaylistSaver(service: service)
    private let card = LiveActivityManager()
    private let keepAlive = BackgroundKeepAlive()
    private var clock = PlaybackClock()
    @Published private(set) var song: SongQuery?
    private var timer: Timer?
    private var lookup: Task<Void, Never>?
    var extras: Task<Void, Never>?
    private var coverLookup: Task<Void, Never>?
    /// The line that was tapped, until its first words can be heard.
    private var jump: (index: Int?, until: Date)?
    private var widgetReload: Task<Void, Never>?
    private var idleSince: Date?
    private var tripLog: TripLog
    private var tripHistory = TripHistory(file: .applicationSupportDirectory.appending(path: "Trips.json"))
    private var tripSavedAt = Date.distantPast

    private init() {
        tripLog = defaults.data(forKey: "trip").flatMap { try? JSONDecoder().decode(TripLog.self, from: $0) } ?? TripLog()
        trips = tripHistory.all(with: tripLog)
        detectsPauseWhenLocked = defaults.object(forKey: "detectsPause") as? Bool ?? true
        translateTo = defaults.string(forKey: "translateTo") ?? ""
        showsPronunciation = defaults.bool(forKey: "showsPronunciation")
        secondLine = defaults.string(forKey: "secondLine").flatMap(SecondLine.init) ?? .next
        everybodySings = defaults.bool(forKey: "everybodySings")
        finishTheLine = defaults.bool(forKey: "finishTheLine")
        clock.detectsPauseWhenLocked = detectsPauseWhenLocked
        for output in AudioOutput.allCases {
            delays[output] = defaults.object(forKey: "delay.\(output.rawValue)") as? Double ?? output.usualDelay
        }

        for name in [Notification.Name.MPMusicPlayerControllerNowPlayingItemDidChange,
                     .MPMusicPlayerControllerPlaybackStateDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: player, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateRoute() }
        }
        updateRoute()
    }

    // MARK: - Start and stop

    func start() async {
        problem = nil
        guard await requestMusicAccess() else {
            problem = .noMusicAccess
            return
        }
        defaults.set(true, forKey: "isWanted")
        if !isRunning {
            isRunning = true
            player.beginGeneratingPlaybackNotifications()
        }
        keepAlive.start()
        updateRoute()
        idleSince = nil
        tick()
        startCard()
        // The widget's own button makes iOS draw the widget again right away.
        SharedStore.save(snapshot)
    }

    func stop() async {
        defaults.set(false, forKey: "isWanted")
        await shutDown()
    }

    /// Also when it isn't running: iOS may have quit the app, with the card and the widget still showing lyrics.
    private func shutDown() async {
        if isRunning { player.endGeneratingPlaybackNotifications() }
        isRunning = false
        pauseTrip()
        timer?.invalidate()
        timer = nil
        lookup?.cancel()
        keepAlive.stop()
        isCardRunning = false
        clock.reset()
        song = nil
        cover = nil
        snapshot = LyricsSnapshot()
        loadExtras()
        cueIndex = nil
        // Waits for both, as iOS may suspend the app right after the button or shortcut that called this.
        await card.end()
        scheduleWidgetReload(after: 0)
        await widgetReload?.value
    }

    /// iOS ends a Live Activity after 8 hours, and only an app on screen may start the next one.
    /// Also picks up again after iOS quit the app, or after a long time without music.
    func appBecameActive() {
        if isRunning {
            keepAlive.start()
            updateRoute()
            // iOS may have paused the app for longer than `stopIfIdle` allows.
            idleSince = nil
            tick()
            // iOS may have skipped a reload. With the app on screen they don't count against the daily limit.
            scheduleWidgetReload(after: 0.5)
            if cover == nil { loadCover() }
            if translationProblem != nil || isTranslationPostponed { loadExtras() }
            startCard()
        } else if defaults.bool(forKey: "isWanted") {
            Task { await start() }
        }
    }

    private func startCard() {
        guard LiveActivityManager.isAllowed else {
            problem = .noLiveActivities
            return
        }
        do {
            try card.start(with: cardState())
            problem = nil
        } catch {
            problem = .noCard
        }
        isCardRunning = card.isRunning
    }

    func requestMusicAccess() async -> Bool {
        if MPMediaLibrary.authorizationStatus() == .authorized { return true }
        return await withCheckedContinuation { continuation in
            MPMediaLibrary.requestAuthorization { @Sendable status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    // MARK: - Following the music

    private func tick() {
        guard isRunning else { return }
        keepAlive.keepRunning()

        guard let item = player.nowPlayingItem else {
            if snapshot.status != .idle {
                clock.reset()
                lookup?.cancel()
                self.song = nil
                cover = nil
                snapshot = LyricsSnapshot(status: .idle)
                loadExtras()
                scheduleWidgetReload(after: 0)
            }
            followTrip(at: 0)
            render()
            stopIfIdle()
            return
        }

        let reported = player.currentPlaybackTime
        let song = SongQuery(title: item.title ?? "", artist: item.artist ?? "",
                             album: item.albumTitle ?? "", duration: item.playbackDuration)
        let event = clock.ingest(PlayerReading(
            trackID: "\(item.persistentID)|\(item.playbackStoreID)|\(song.cacheKey)",
            position: reported.isFinite ? reported : 0,
            duration: song.duration,
            isPlaying: player.playbackState == .playing,
            isOnScreen: UIApplication.shared.applicationState == .active,
            isLocked: !UIApplication.shared.isProtectedDataAvailable,
            date: .now))

        switch event {
        case .none:
            guard clock.hasDrifted(from: snapshot) else { break }
            copyClock()
            scheduleWidgetReload(after: 0.5)
        case .newTrack:
            self.song = song
            cover = nil
            jump = nil
            setVersion(nil)
            snapshot = LyricsSnapshot(title: song.title, artist: song.artist, status: .loading,
                                      duration: song.duration, delay: delay, secondLine: secondLine)
            copyClock()
            loadCover()
            loadLyrics(for: song)
            // Usually replaced by the reload with the lyrics: iOS allows only so many a day.
            scheduleWidgetReload(after: 5)
        case .seek, .paused, .resumed:
            copyClock()
            scheduleWidgetReload(after: 0.5)
        }

        if reported.isFinite { followTrip(at: reported) }
        render()
        stopIfIdle()
    }

    private func copyClock() {
        snapshot.anchorPosition = clock.anchorPosition
        snapshot.anchorDate = clock.anchorDate
        snapshot.isPlaying = clock.isPlaying
        snapshot.duration = clock.duration
    }

    private func loadLyrics(for song: SongQuery) {
        lookup?.cancel()
        let trackID = clock.trackID, choice = choices[song.cacheKey]
        lookup = Task { [service] in
            while true {
                let result = await service.lyrics(for: song, choice: choice)
                guard !Task.isCancelled, clock.trackID == trackID else { return }
                if snapshot.status != result.status {
                    snapshot.status = result.status
                    snapshot.cues = result.cues
                    setVersion(choice == LyricsVersion.off ? choice : result.id)
                    copyClock()
                    assignSingers()
                    assignBlanks()
                    loadExtras()
                    // Saved lyrics are here before the first sound is. The widget would stay ahead for the whole song.
                    scheduleWidgetReload(after: 1)
                    render()
                }
                // A tunnel or a garage: the connection may be back before the song is over.
                guard result.status == .offline else { return }
                repeat { try? await Task.sleep(for: .seconds(15)) } while !Task.isCancelled && !clock.isPlaying
            }
        }
    }

    /// Apple Music may have no cover yet when a song has only just begun, so this asks a few times.
    private func loadCover() {
        coverLookup?.cancel()
        // Right away if possible: then the widget gets it together with the lyrics.
        guard !takeCover() else { return }
        coverLookup = Task {
            for wait in [1, 3, 8] {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, isRunning else { return }
                guard takeCover() else { continue }
                // iOS allows only so many reloads a day.
                let widgets = try? await WidgetCenter.shared.currentConfigurations()
                guard !Task.isCancelled, snapshot.status != .loading, widgets?.contains(where: {
                    $0.widgetConfigurationIntent(of: LyricsWidgetOptions.self)?.usesCoverColor == true
                }) == true else { return }
                return scheduleWidgetReload(after: 0.5)
            }
        }
    }

    private func takeCover() -> Bool {
        cover = player.nowPlayingItem?.artwork?.image(at: CGSize(width: 120, height: 120))
        snapshot.tint = cover.flatMap(CoverTint.init)
        return cover != nil
    }

    /// Changes the lines without changing which one is sung.
    func setCues(_ change: (Int, inout LyricCue) -> Void) {
        var cues = snapshot.cues
        for index in cues.indices { change(index, &cues[index]) }
        guard cues != snapshot.cues else { return }
        snapshot.cues = cues
        if snapshot.secondLine != .next { scheduleWidgetReload(after: 0.5) }
        render()
    }

    /// Once per song, so that every screen says the same.
    private func assignSingers() {
        let singers = everybodySings ? Singer.of(snapshot.cues.map(\.text)) : []
        setCues { index, cue in cue.singer = singers.isEmpty ? nil : singers[index] }
    }

    private func assignBlanks() {
        let blanks = finishTheLine ? Blank.of(snapshot.cues, duration: snapshot.duration) : []
        setCues { index, cue in cue.blank = blanks.isEmpty ? nil : blanks[index] }
    }

    // MARK: - The recap of a drive

    private func followTrip(at position: TimeInterval) {
        guard output == .carPlay else { return }
        let now = Date.now
        let play = song.flatMap { $0.title.isEmpty ? nil : Trip.Play(title: $0.title, artist: $0.artist, tint: snapshot.tint) }
        let hasCounted = tripLog.follow(play, at: position, isPlaying: clock.isPlaying && !clock.isPastEnd(at: now), date: now)
        if hasCounted || now.timeIntervalSince(tripSavedAt) >= 60 { saveTrip() }
    }

    /// Call before `output` changes.
    private func pauseTrip() {
        guard output == .carPlay else { return }
        tripLog.pause()
        saveTrip()
    }

    private func saveTrip() {
        tripSavedAt = .now
        tripHistory.take(from: &tripLog)
        let trips = tripHistory.all(with: tripLog)
        if self.trips != trips { self.trips = trips }
        defaults.set(try? JSONEncoder().encode(tripLog), forKey: "trip")
    }

    func isGoingOn(_ trip: Trip) -> Bool { trip.id == tripLog.trip?.id && isRunning && output == .carPlay && !tripLog.isOver }

    /// Except the one that is going on.
    func deleteTrips(_ ids: Set<Trip.ID>) {
        tripHistory.delete(ids.subtracting(trips.filter(isGoingOn).map(\.id)), from: &tripLog)
        saveTrip()
    }

    // MARK: - What the person changes

    var delay: Double { (delays[output] ?? 0) + songDelay }

    /// Each version of the lyrics has its own timing.
    private var songDelays: [String: Double] {
        get { defaults.dictionary(forKey: "songDelays") as? [String: Double] ?? [:] }
        set { defaults.set(newValue, forKey: "songDelays") }
    }
    private var songDelayKey: String { "\(song?.cacheKey ?? "")|\(versionID ?? 0)" }

    private func setVersion(_ version: Int?) {
        versionID = version
        songDelay = songDelays[songDelayKey] ?? 0
        snapshot.delay = delay
    }

    /// Per song, by `SongQuery.cacheKey`.
    private var choices: [String: Int] {
        get { defaults.dictionary(forKey: "choices") as? [String: Int] ?? [:] }
        set { defaults.set(newValue, forKey: "choices") }
    }

    func setDelay(_ seconds: Double, for output: AudioOutput) {
        delays[output] = Self.tenths(seconds, limit: 3)
        defaults.set(delays[output], forKey: "delay.\(output.rawValue)")
        if output == self.output { delayChanged() }
    }

    func setSongDelay(_ seconds: Double, fromCard: Bool = false) {
        guard song != nil else { return }
        songDelay = Self.tenths(seconds, limit: 10)
        songDelays[songDelayKey] = songDelay == 0 ? nil : songDelay
        delayChanged()
        if fromCard { card.sendNow() }
    }

    /// Without rounding, a few steps of 0.1 end up at 0.30000000000000004.
    private static func tenths(_ seconds: Double, limit: Double) -> Double {
        let rounded = (seconds * 10).rounded() / 10
        return rounded == 0 ? 0 : min(max(rounded, -limit), limit) // no "-0.0"
    }

    private func delayChanged() {
        snapshot.delay = delay
        guard isRunning else { return }
        scheduleWidgetReload(after: 1)
        render()
    }

    func versions() async throws -> [LyricsVersion] {
        guard let song else { return [] }
        return try await service.versions(of: song)
    }

    var isVersionChosen: Bool { song.map { choices[$0.cacheKey] != nil } ?? false }

    /// nil = the app chooses.
    func choose(_ version: Int?) {
        guard let song else { return }
        choices[song.cacheKey] = version
        setVersion(version)
        snapshot.status = .loading
        snapshot.cues = []
        loadExtras()
        loadLyrics(for: song)
        render()
    }

    /// `nil` deletes them.
    func saveOwnLyrics(_ lrc: String?, for song: SongQuery, isNewTiming: Bool) async throws {
        if let lrc { try await service.saveOwnLyrics(lrc, for: song) } else { await service.deleteOwnLyrics(for: song) }
        // A correction of the old timing would spoil the new one.
        if lrc == nil || isNewTiming { songDelays["\(song.cacheKey)|\(LyricsVersion.own)"] = nil }
        guard lrc != nil || choices[song.cacheKey] == LyricsVersion.own else { return }
        let choice = lrc == nil ? nil : LyricsVersion.own
        // The person may have been typing for longer than the song played.
        if song == self.song { choose(choice) } else { choices[song.cacheKey] = choice }
    }

    func togglePlayback() {
        if player.playbackState == .playing { player.pause() } else { player.play() }
    }

    /// Plays the song from a line.
    func jump(to cue: LyricCue) {
        play(from: cue.start + songDelay)
        // Bluetooth and CarPlay sound arrives late. The line before must not show until then.
        jump = (snapshot.cues.firstIndex(of: cue), .now + max(0, delay - songDelay) + 0.3)
        tick()
    }

    func play(from position: TimeInterval) {
        player.currentPlaybackTime = max(0, position)
        if player.playbackState != .playing { player.play() }
    }

    /// The part of the song that can be heard now. Over Bluetooth that is a little behind the player.
    var heardPosition: TimeInterval { max(0, player.currentPlaybackTime - (delays[output] ?? 0)) }

    // MARK: - Output

    private func render() {
        guard isRunning else { return }
        let position = clock.position(at: .now) - delay
        var index = snapshot.cues.index(at: position)
        if let jump, .now < jump.until { index = jump.index }
        if index != cueIndex { cueIndex = index }
        var blank = index.flatMap { snapshot.cues.dropFirst($0).first?.blank }
        if let word = blank, position >= word.until { blank = nil }
        if blank != missing { missing = blank }
        card.update(cardState())
        if card.isRunning != isCardRunning { isCardRunning = card.isRunning }
        scheduleTick()
    }

    /// Wakes up when the next line or a missing word is due, and in between only as often as the clock needs.
    private func scheduleTick() {
        timer?.invalidate()
        let next = missing?.until ?? snapshot.cues.dropFirst((cueIndex ?? -1) + 1).first?.start
        let wait = clock.wait(until: next.map { $0 + delay }, at: .now)
        let timer = Timer(timeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // .common: keeps ticking while the person scrolls.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func cardState() -> LyricsActivityAttributes.ContentState {
        let now = Date.now
        var frame = snapshot.frame(at: clock.position(at: now), date: now)
        if clock.isPastEnd(at: now) { frame = LyricsFrame(date: now, current: "♪", songLine: frame.songLine, isLyric: true) }
        // From the snapshot, not the clock: these dates must not wobble with each reading.
        let start = snapshot.anchorDate.addingTimeInterval(-snapshot.anchorPosition)
        let hasProgress = snapshot.isPlaying && snapshot.duration > 0
        return .init(current: frame.current, next: frame.next, songLine: frame.songLine, isLyric: frame.isLyric,
                     isPaused: frame.isPaused, songStart: hasProgress ? start : nil,
                     songEnd: hasProgress ? start.addingTimeInterval(snapshot.duration) : nil,
                     countdown: frame.countdown, songDelay: songDelay, tint: snapshot.tint, isPlaying: snapshot.isPlaying,
                     singer: frame.singer, nextSinger: frame.nextSinger, missing: frame.missing, nextMissing: frame.nextMissing)
    }

    /// Saves for the widget and asks iOS to draw it again. Skipping through songs makes one reload.
    private func scheduleWidgetReload(after seconds: Double) {
        widgetReload?.cancel()
        widgetReload = Task {
            if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
            guard !Task.isCancelled else { return }
            // Off screen, an iPhone ignores reloads (iOS 27.2) unless the app has just performed an action.
            // Apple doesn't document this. If the widget stops following the songs, look here first.
            _ = try? await WidgetReloadIntent().donate()
            copyClock()
            SharedStore.save(snapshot)
            WidgetCenter.shared.reloadTimelines(ofKind: SharedStore.widgetKind)
        }
    }

    // MARK: - Housekeeping

    private func updateRoute() {
        guard let port = AVAudioSession.sharedInstance().currentRoute.outputs.first else { return }
        let kind: AudioOutput
        switch port.portType {
        case .carAudio: kind = .carPlay
        case .bluetoothA2DP, .bluetoothLE, .bluetoothHFP: kind = .bluetooth
        case .airPlay: kind = .airPlay
        case .headphones, .usbAudio: kind = .wired
        default: kind = .speaker
        }
        guard kind != output else { return }
        pauseTrip()
        output = kind
        delayChanged()
    }

    /// Saves battery: stops after 30 minutes (`idleLimit`) without music, but never while connected to the car,
    /// where nobody should have to pick up the phone to start it again.
    private func stopIfIdle() {
        guard !clock.isPlaying || clock.isPastEnd(at: .now), output != .carPlay else {
            idleSince = nil
            return
        }
        let since = idleSince ?? .now
        idleSince = since
        if Date.now.timeIntervalSince(since) > LyricsSnapshot.idleLimit { Task { await shutDown() } }
    }

    /// `fix` is for when it is off.
    var diagnostics: [(name: String, isGood: Bool, fix: String)] {
        [("Lyrics Card", isCardRunning, "Turn on Live Activities for Senandung in Settings."),
         ("Background Sound", keepAlive.isAudioRunning, "Lyrics may stop when you lock your iPhone. It comes back by itself after a call."),
         ("Background Location", keepAlive.isLocationRunning, "Lyrics may stop when you lock your iPhone. Allow Location for Senandung in Settings."),
         ("Widget", SharedStore.isAvailable, "The widget can't get the lyrics. Check App Groups in Xcode.")]
    }
}
