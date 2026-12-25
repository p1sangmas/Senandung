//  LyricsLiveActivity.swift
//  The Lock Screen, Dynamic Island and CarPlay Dashboard card.

import ActivityKit
import SwiftUI
import WidgetKit

struct LyricsLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            LyricsCard(state: context.state, isStale: context.isStale)
        } dynamicIsland: { context in
            // Stale: iOS quit the app, maybe while music played, and nothing updates this card any more.
            let showsStop = context.state.isPlaying == false || context.isStale
            return DynamicIsland {
                // Beside the camera, where it takes the least height from the lyrics.
                DynamicIslandExpandedRegion(.trailing) {
                    if showsStop {
                        Button(intent: StopLyricsIntent()) {
                            Text("Stop Lyrics").font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                                .padding(.horizontal, 10).frame(minHeight: 28)
                                .background(.white.opacity(0.18), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge) // no room for more
                        .padding(.trailing, 8) // away from the round corner
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        LyricsText(current: context.state.current, next: context.state.next,
                                   singer: context.state.singer, nextSinger: context.state.nextSinger,
                                   missing: context.state.missing, nextMissing: context.state.nextMissing,
                                   isLyric: context.state.isLyric, isPaused: context.state.isPaused,
                                   countdown: context.state.countdown, size: 18)
                            // Under the button, long lyrics shrink a little. At large text sizes iOS would cut off the song's name.
                            .frame(maxWidth: .infinity, maxHeight: showsStop ? 60 : nil, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: showsStop)
                            .lyricPush([context.state.current, context.state.next])
                        SongLine(text: context.state.songLine, isPaused: context.state.isPaused)
                    }
                    // The island's round corners cut off what sits in them.
                    .padding([.horizontal, .bottom], 8)
                }
            } compactLeading: {
                Image(systemName: "music.note")
            } compactTrailing: {
                if let singer = context.state.singer, !context.state.isPaused {
                    singer.mark
                } else {
                    Image(systemName: context.state.isPaused ? "pause.fill" : "quote.bubble.fill")
                }
            } minimal: {
                Image(systemName: "quote.bubble.fill")
            }
        }
        // .small is the size that CarPlay (and the Apple Watch Smart Stack) shows.
        .supplementalActivityFamilies([.small])
    }
}

struct LyricsCard: View {
    @Environment(\.activityFamily) private var family
    var state: LyricsActivityAttributes.ContentState
    var isStale: Bool

    private var current: String { isStale ? "Lyrics stopped" : state.current }
    private var next: String { isStale ? "Open Senandung to go on" : state.next }
    private var singer: Singer? { isStale ? nil : state.singer }
    private var nextSinger: Singer? { isStale ? nil : state.nextSinger }
    private var missing: String? { isStale ? nil : state.missing }
    private var nextMissing: String? { isStale ? nil : state.nextMissing }
    private var countdown: ClosedRange<Date>? { isStale ? nil : state.countdown }
    private var coverColor: Color? { isStale ? nil : state.tint?.background }

    var body: some View {
        switch family {
        case .small:
            // The car: only the words, as large as they fit.
            LyricsText(current: current, next: next, singer: singer, nextSinger: nextSinger, missing: missing, nextMissing: nextMissing,
                       isLyric: state.isLyric && !isStale, isPaused: state.isPaused, countdown: countdown, size: 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .lyricPush([current, next])
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
        default:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    SongLine(text: state.songLine, isPaused: state.isPaused).frame(maxWidth: .infinity, alignment: .leading)
                    // Not on the car's card, where iOS turns buttons off.
                    if state.isLyric, !isStale { timing }
                }
                .padding(.vertical, -3) // the buttons are taller than the song's name
                .dynamicTypeSize(...DynamicTypeSize.xxLarge) // no room for more, see below
                LyricsText(current: current, next: next, singer: singer, nextSinger: nextSinger, missing: missing, nextMissing: nextMissing,
                           isLyric: state.isLyric && !isStale, isPaused: state.isPaused, countdown: countdown, size: 21)
                    // iOS cuts off a card that is taller than 160. The longest lyrics shrink a little instead.
                    .frame(maxWidth: .infinity, minHeight: 62, maxHeight: 88, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .lyricPush([current, next])
                if let start = state.songStart, let end = state.songEnd, start < end, !state.isPaused, !isStale {
                    ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                }
            }
            .padding(14)
            .foregroundStyle(.white, .white.opacity(coverColor == nil ? 0.6 : 0.82))
            // The album cover's color, or black like the Dynamic Island. By default iOS picks, and not always to match the phone.
            .activityBackgroundTint(coverColor ?? .black)
            .activitySystemActionForegroundColor(.white)
            .tint(.white)
            .environment(\.colorScheme, .dark)
        }
    }

    /// Moves the lyrics of this song. What changed shows in between.
    @ViewBuilder private var timing: some View {
        step("Earlier", by: -0.2)
        if state.songDelay != 0 { Text(state.songDelay.asDelay).monospacedDigit().font(.caption2.weight(.semibold)) }
        step("Later", by: 0.2)
    }

    private func step(_ name: LocalizedStringKey, by seconds: Double) -> some View {
        Button(intent: AdjustTimingIntent(seconds: seconds)) {
            Text(name).font(.caption.weight(.semibold)).padding(.horizontal, 10).frame(minHeight: 28)
                .background(coverColor == nil ? .white.opacity(0.18) : .black.opacity(0.25), in: .capsule)
        }
        .buttonStyle(.plain)
    }
}
