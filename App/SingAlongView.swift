//  SingAlongView.swift
//  The phone on its side: only the words, as large as they fit.

import SwiftUI

struct SingAlongView: View {
    @ObservedObject var engine: LyricsEngine

    var body: some View {
        let cues = engine.snapshot.cues, index = engine.cueIndex
        let cue = index.map { cues[$0] } ?? LyricCue(start: 0, text: "")
        let next = cues.upcoming(after: index, limit: 1).first
        VStack(alignment: .leading, spacing: 14) {
            if cue.isInstrumental {
                GapDots(engine: engine, cue: cue, end: next?.start ?? engine.snapshot.duration,
                        isPlaying: engine.snapshot.isPlaying, size: 34)
                    .frame(height: 64)
                    .accessibilityLabel("Instrumental break")
            } else {
                SungText(text: Text(cue.text, by: cue.singer, missing: engine.missing?.word), isMarked: cue.singer != nil, hasGap: cue.blank != nil, size: 60, weight: .bold, smallest: 0.35)
                    .imageScale(.small)
                    .layoutPriority(1)
                ForEach([cue.pronunciation, cue.translation].compactMap(\.self), id: \.self) {
                    Text($0).font(.system(size: 28, weight: .semibold, design: .rounded))
                }
                .invisible(engine.missing != nil)
            }
            if let next {
                SungText(text: Text(next.text.replacingOccurrences(of: "\n", with: " / "), by: next.singer, missing: next.blank?.word),
                         isMarked: next.singer != nil, hasGap: next.blank != nil, size: 28, weight: .semibold, smallest: 0.35)
                    .opacity(0.62).lineLimit(2)
            }
        }
        .minimumScaleFactor(0.35)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .lyricPush([cue.text, next?.text ?? ""])
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}
