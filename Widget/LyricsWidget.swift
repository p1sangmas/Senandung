//  LyricsWidget.swift
//  The Home Screen, Lock Screen, StandBy and CarPlay widget.
//  A widget can't run code all the time, so each song is handed to iOS as a finished timeline: one
//  entry per lyric with the second it is due. The app reloads it when the song changes, or after a
//  seek or a pause.

import SwiftUI
import WidgetKit

struct LyricsEntry: TimelineEntry {
    var date: Date
    var frame: LyricsFrame
    var tint: CoverTint?
    var options = LyricsWidgetOptions()

    var visibleTint: CoverTint? {
        options.usesCoverColor && !frame.isStopped && tint?.background != nil ? tint : nil
    }
}

struct LyricsProvider: AppIntentTimelineProvider {
    private static let sample = LyricsFrame(date: .now, current: "The line being sung", before: LyricCue(start: 0, text: "The line before"),
                                            after: ["And the one after it", "Then another", "And one more"].map { LyricCue(start: 0, text: $0) },
                                            songLine: "Song · Artist", isLyric: true)

    func placeholder(in context: Context) -> LyricsEntry {
        LyricsEntry(date: .now, frame: Self.sample)
    }

    func snapshot(for options: LyricsWidgetOptions, in context: Context) async -> LyricsEntry {
        let now = Date.now
        let snapshot = SharedStore.load()
        let useSample = context.isPreview || snapshot.cues.isEmpty
        return LyricsEntry(date: now, frame: useSample ? Self.sample : snapshot.frame(at: snapshot.position(at: now), date: now),
                           tint: snapshot.tint, options: options)
    }

    func timeline(for options: LyricsWidgetOptions, in context: Context) async -> Timeline<LyricsEntry> {
        let snapshot = SharedStore.load()
        let (frames, reload) = snapshot.timeline(from: .now)
        let entries = frames.map { LyricsEntry(date: $0.date, frame: $0, tint: snapshot.tint, options: options) }
        return Timeline(entries: entries, policy: reload.map { .after($0) } ?? .never)
    }
}

struct LyricsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: SharedStore.widgetKind, intent: LyricsWidgetOptions.self,
                               provider: LyricsProvider()) { entry in
            LyricsWidgetView(frame: entry.frame, textScale: entry.options.textSize.scale,
                             showsSecondLine: entry.options.showsSecondLine, tint: entry.visibleTint)
                .containerBackground(for: .widget) { WidgetBackground(tint: entry.visibleTint) }
        }
        .configurationDisplayName("Live Lyrics")
        .description("The line being sung in Apple Music.")
        // CarPlay shows systemSmall.
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

struct WidgetBackground: View {
    var tint: CoverTint?

    var body: some View {
        if let color = tint?.background {
            color
        } else {
            Rectangle().fill(.fill.tertiary)
        }
    }
}

struct LyricsWidgetView: View {
    @Environment(\.widgetFamily) private var environmentFamily
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    var frame: LyricsFrame
    var textScale: CGFloat = 1
    var showsSecondLine = true
    var tint: CoverTint?
    /// Only for looking at a size outside a widget.
    var fixedFamily: WidgetFamily?

    private var family: WidgetFamily { fixedFamily ?? environmentFamily }
    @ScaledMetric(relativeTo: .headline) private var lockScreenSize = 17.0
    private var size: CGFloat { (family == .systemSmall ? 18 : 22) * textScale }

    var body: some View {
        // CarPlay and StandBy take the background away.
        if tint != nil, showsBackground {
            content.foregroundStyle(.white, .white.opacity(0.82))
        } else {
            content
        }
    }

    @ViewBuilder private var content: some View {
        switch family {
        case _ where frame.isStopped:
            start
        case .accessoryRectangular:
            LyricsText.words(frame.current, by: frame.singer, missing: frame.missing, countdown: frame.countdown)
                .font(.system(size: lockScreenSize * textScale, weight: .semibold))
                .lineLimit(3)
                .minimumScaleFactor(0.6)
                .gapLine(frame.missing != nil)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .lyricPush([frame.current])
        case .systemLarge:
            withSongLine {
                // As many of the coming lines as fit.
                ViewThatFits(in: .vertical) {
                    ForEach((0...frame.after.count).reversed(), id: \.self) { count in page(coming: count) }
                }
                .lyricPush([frame.current] + frame.after.map(\.text))
            }
        default:
            withSongLine {
                // The words being sung must fit. The second line stays only while they can keep two thirds
                // of their size beside it, which the hidden copy measures.
                ViewThatFits(in: .vertical) {
                    if showsSecondLine {
                        lyrics(next: frame.next, size: size * 2 / 3)
                            .hidden()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay(alignment: .topLeading) { lyrics(next: frame.next, size: size) }
                    }
                    lyrics(next: "", size: size)
                }
                .lyricPush([frame.current, frame.next])
            }
        }
    }

    private func withSongLine(@ViewBuilder _ lyrics: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            lyrics().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            SongLine(text: frame.songLine, isPaused: frame.isPaused)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func lyrics(next: String, size: CGFloat) -> some View {
        LyricsText(current: frame.current, next: next, singer: frame.singer, nextSinger: frame.nextSinger, missing: frame.missing,
                   nextMissing: frame.nextMissing, isLyric: frame.isLyric, isPaused: frame.isPaused, countdown: frame.countdown,
                   size: size, lineLimit: nil)
    }

    /// The large widget: the line before, the one being sung, and the next few.
    private func page(coming count: Int) -> some View {
        VStack(alignment: .leading, spacing: size * 0.45) {
            if let before = frame.before { other(before, missing: nil) }
            lyrics(next: showsSecondLine ? frame.extra ?? "" : "", size: size * 1.15)
            ForEach(frame.after.prefix(count).indices, id: \.self) { other(frame.after[$0], missing: frame.after[$0].blank?.word) }
        }
    }

    private func other(_ line: LyricCue, missing: String?) -> some View {
        Text(line.text.replacingOccurrences(of: "\n", with: " / "), by: line.singer, missing: missing)
            .font(.system(size: size * 0.8, weight: .semibold, design: .rounded))
            .lineLimit(2)
            .gapLine(missing != nil)
            .foregroundStyle(.secondary)
    }

    /// Also works on the touchscreen of a car.
    @ViewBuilder private var start: some View {
        if family == .accessoryRectangular {
            Button(intent: StartLyricsIntent()) {
                Label("Start Lyrics", systemImage: "quote.bubble.fill").font(.headline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.plain)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "quote.bubble.fill").font(.title2).foregroundStyle(Color(.accent)).widgetAccentable()
                Text("Play a song in Apple Music.")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .minimumScaleFactor(0.7)
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                Button(intent: StartLyricsIntent()) {
                    Text("Start Lyrics").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 28)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(Color(.accent))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
    }
}
