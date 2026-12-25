//  LyricsShortcuts.swift
//  What the Shortcuts app offers, so an automation (When CarPlay connects) can run it.

import AppIntents

/// Does nothing. Donated before a widget reload, see `LyricsEngine.scheduleWidgetReload`.
struct WidgetReloadIntent: AppIntent {
    static var title: LocalizedStringResource = "Update the Widget"
    static var isDiscoverable = false

    func perform() async throws -> some IntentResult { .result() }
}

struct SenandungShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartLyricsIntent(), phrases: ["Start \(.applicationName)"],
                    shortTitle: "Start Live Lyrics", systemImageName: "quote.bubble")
    }
}
