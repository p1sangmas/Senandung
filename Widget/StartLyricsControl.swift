//  StartLyricsControl.swift
//  The button for Control Center, the Lock Screen and the Action button.

import SwiftUI
import WidgetKit

struct StartLyricsControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "StartLyrics") {
            ControlWidgetButton(action: StartLyricsIntent()) {
                Label("Start Live Lyrics", systemImage: "quote.bubble")
            }
        }
        .displayName("Start Live Lyrics")
        .description("Shows lyrics for the song playing in Apple Music.")
    }
}
