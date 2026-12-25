//  LyricsList.swift
//  The whole song, scrolling along with the music.

import SwiftUI
import Translation

struct LyricsList: View {
    @ObservedObject var engine: LyricsEngine
    var cues: [LyricCue]
    /// By a sheet, where iOS can't ask about downloading a language.
    var isCovered: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// False while the person looks around in the song.
    @State private var isFollowing = true
    @State private var lookedAroundAt: Date?

    /// Shared by the lines and the scroll, so that they move as one. No bounce: it distracts from reading.
    fileprivate static let lineChange = Animation.smooth(duration: 0.5)
    /// The time before the first line, which most lyrics don't mention.
    private static let intro = -1

    private var hasIntro: Bool {
        cues.first.map { !$0.isInstrumental && $0.start >= CueBuilder.minimumGap } ?? false
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if let problem = engine.translationProblem {
                        Text(problem).font(.footnote).foregroundStyle(Color.quiet)
                    }
                    if hasIntro { row(LyricCue(start: 0, text: ""), at: Self.intro) }
                    ForEach(cues.indices, id: \.self) { row(cues[$0], at: $0) }
                    // Lets the last lines come up to where the others are sung.
                    Color.clear.containerRelativeFrame(.vertical) { height, _ in height * 0.55 }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
            }
            .onChange(of: engine.cueIndex, initial: true) { old, new in
                if isFollowing { scroll(proxy, isAnimated: old != new) }
            }
            .onChange(of: isFollowing) {
                guard isFollowing else { return }
                lookedAroundAt = nil
                scroll(proxy, isAnimated: true)
            }
            // The marks make some lines longer, which moves the others.
            .onChange(of: engine.everybodySings) { if isFollowing { scroll(proxy, isAnimated: false) } }
            .onScrollPhaseChange { _, phase in
                if phase == .interacting {
                    isFollowing = false
                    lookedAroundAt = nil
                } else if phase == .idle, !isFollowing {
                    lookedAroundAt = .now
                }
            }
            .task(id: lookedAroundAt) {
                guard lookedAroundAt != nil, (try? await Task.sleep(for: .seconds(5))) != nil else { return }
                isFollowing = true
            }
            .overlay(alignment: .bottom) {
                if !isFollowing {
                    Button("Current Line") { isFollowing = true }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .padding(.bottom, 12)
                        .transition(.opacity)
                }
            }
            .animation(.smooth(duration: 0.3), value: isFollowing)
        }
        .translationTask(isCovered || scenePhase != .active ? nil : engine.translationRequest) { session in
            await engine.translateOnScreen(with: session)
        }
    }

    private func row(_ cue: LyricCue, at index: Int) -> some View {
        let isCurrent = index == engine.cueIndex ?? Self.intro
        let end = index + 1 < cues.count ? cues[index + 1].start : engine.snapshot.duration
        let missing = isCurrent ? engine.missing : index > engine.cueIndex ?? Self.intro ? cue.blank : nil
        return LyricRow(engine: engine, cue: cue, missing: missing?.word, end: end, isCurrent: isCurrent,
                        isPlaying: isCurrent && engine.snapshot.isPlaying, reduceMotion: reduceMotion,
                        isFollowing: $isFollowing)
            .id(index)
    }

    private func scroll(_ proxy: ScrollViewProxy, isAnimated: Bool) {
        withAnimation(isAnimated && !reduceMotion ? Self.lineChange : nil) {
            proxy.scrollTo(engine.cueIndex ?? (hasIntro ? Self.intro : 0), anchor: UnitPoint(x: 0.5, y: 0.3))
        }
    }
}

/// Gets plain values, so that a change of line draws two rows again and not the whole song.
private struct LyricRow: View {
    let engine: LyricsEngine
    var cue: LyricCue
    var missing: String?
    var end: TimeInterval
    var isCurrent: Bool
    var isPlaying: Bool
    var reduceMotion: Bool
    @Binding var isFollowing: Bool

    var body: some View {
        Button {
            engine.jump(to: cue)
            isFollowing = true
        } label: {
            content
                // Opacity, as a change of style would not fade. The others shrink instead of
                // this one growing, so that no line wraps again or runs off the edge.
                .animation(LyricsList.lineChange) {
                    $0.opacity(isCurrent ? 1 : 0.62)
                        .scaleEffect(isCurrent || reduceMotion ? 1 : 0.76, anchor: .leading)
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(cue.isInstrumental ? "Instrumental break" : [cue.singer?.name, cue.text.spoken(without: missing), missing == nil ? cue.translation ?? "" : ""].compactMap(\.self).joined(separator: "\n"))
        .accessibilityHint("Plays the song from here.")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    @ViewBuilder private var content: some View {
        if cue.isInstrumental {
            GapDots(engine: engine, cue: cue, end: end, isCurrent: isCurrent, isPlaying: isPlaying).frame(height: 30)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(cue.text, by: cue.singer, missing: missing).font(.system(.title, design: .rounded, weight: .bold)).imageScale(.small).gapLine(cue.blank != nil)
                Group {
                    if let sound = cue.pronunciation { Text(sound).font(.system(.title2, design: .rounded, weight: .semibold)) }
                    if let translation = cue.translation { Text(translation).font(.system(.title3, design: .rounded, weight: .medium)) }
                }
                .invisible(missing != nil)
            }
            .multilineTextAlignment(.leading)
        }
    }
}

/// Three dots that light up one by one until the next line, so that people know when to come in.
struct GapDots: View {
    let engine: LyricsEngine
    var cue: LyricCue
    var end: TimeInterval
    var isCurrent = true
    var isPlaying: Bool
    var size: CGFloat = 16

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !isPlaying)) { context in
            let progress = isCurrent ? progress(at: context.date) : 0
            HStack(spacing: size * 0.6) {
                ForEach(0..<3) {
                    Circle().frame(width: size).opacity(0.32 + 0.68 * min(max(progress * 3 - Double($0), 0), 1))
                }
            }
        }
    }

    private func progress(at date: Date) -> Double {
        guard end > cue.start else { return 0 }
        let position = engine.snapshot.position(at: date) - engine.snapshot.delay
        return min(max((position - cue.start) / (end - cue.start), 0), 1)
    }
}
