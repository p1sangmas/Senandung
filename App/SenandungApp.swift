import SwiftUI

@main
struct SenandungApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        StartLyricsIntent.start = {
            await LyricsEngine.shared.start()
            return LyricsEngine.shared.problem?.message
        }
        StopLyricsIntent.stop = { await LyricsEngine.shared.stop() }
        AdjustTimingIntent.adjust = {
            let engine = LyricsEngine.shared
            // iOS closed the app, and the card is a leftover. Bring it back to life; the next tap adjusts it.
            if engine.isRunning { engine.setSongDelay(engine.songDelay + $0, fromCard: true) } else { await engine.start() }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(engine: .shared, saver: LyricsEngine.shared.saver)
        }
        .onChange(of: scenePhase) { _, phase in
            // The only moment iOS lets the app start a new card, e.g. after its 8-hour limit.
            if phase == .active { LyricsEngine.shared.appBecameActive() }
        }
    }
}
