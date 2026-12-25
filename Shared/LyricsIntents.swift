//  LyricsIntents.swift (app + widget)
//  "Start Live Lyrics" for Shortcuts, Control Center, the Lock Screen, the Action button and the widget,
//  "Stop Live Lyrics" for Shortcuts and the Dynamic Island, and the timing buttons on the Lock Screen card.
//  The widget extension only shows the buttons. iOS runs the action in the app, without opening it.

import AppIntents

struct StartLyricsIntent: LiveActivityIntent, AudioPlaybackIntent {
    static var title: LocalizedStringResource = "Start Live Lyrics"
    static var description = IntentDescription("Shows lyrics for the song playing in Apple Music.")

    /// Set by the app, as the engine isn't part of the widget extension. Returns what went wrong.
    @MainActor static var start: () async -> String? = { "Open Senandung and tap Start Lyrics." }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let problem = await Self.start() { throw StartProblem(text: problem) }
        return .result()
    }
}

struct StopLyricsIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop Live Lyrics"

    /// Set by the app, like `StartLyricsIntent.start`.
    @MainActor static var stop: () async -> Void = {}

    @MainActor
    func perform() async throws -> some IntentResult {
        await Self.stop()
        return .result()
    }
}

/// "Earlier" and "Later" on the Lock Screen card.
struct AdjustTimingIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Adjust Lyrics Timing"
    static var isDiscoverable = false

    @Parameter(title: "Seconds") var seconds: Double

    /// Set by the app, like `StartLyricsIntent.start`.
    @MainActor static var adjust: (Double) async -> Void = { _ in }

    init() {}
    init(seconds: Double) { self.seconds = seconds }

    @MainActor
    func perform() async throws -> some IntentResult {
        await Self.adjust(seconds)
        return .result()
    }
}

struct StartProblem: Error, CustomLocalizedStringResourceConvertible {
    var text: String
    var localizedStringResource: LocalizedStringResource { "\(text)" }
}
