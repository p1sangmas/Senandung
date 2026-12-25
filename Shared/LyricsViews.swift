//  LyricsViews.swift (app + widget)
//  The text blocks that every surface shares.

import SwiftUI

/// The line being sung, large, with the next one under it.
struct LyricsText: View {
    var current: String
    var next: String
    var singer: Singer?
    var nextSinger: Singer?
    var missing: String?
    var nextMissing: String?
    var isLyric: Bool
    var isPaused = false
    var countdown: ClosedRange<Date>?
    var size: CGFloat
    /// For `current`; nil is as many as fit. The Live Activity keeps 3, because iOS cuts off a tall card.
    var lineLimit: Int? = 3
    var alignment: HorizontalAlignment = .leading

    private var textAlignment: TextAlignment { alignment == .center ? .center : .leading }

    var body: some View {
        VStack(alignment: alignment, spacing: size * 0.25) {
            SungText(text: Self.words(current, by: singer, missing: missing, countdown: countdown), isMarked: singer != nil, hasGap: missing != nil,
                     size: isLyric ? size : size * 0.8, weight: .bold, smallest: 0.6)
                .lineLimit(lineLimit)
                // After `lineLimit`: a plain Text would ignore the widget's own secondary color.
                .foregroundStyle(isLyric && !isPaused ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                .imageScale(.small)
                .contentTransition(.opacity)
                .layoutPriority(1)
            if !next.isEmpty {
                SungText(text: Text(next.replacingOccurrences(of: "\n", with: " / "), by: nextSinger, missing: nextMissing), isMarked: nextSinger != nil, hasGap: nextMissing != nil,
                         size: size * 0.65, weight: .medium, smallest: 0.8)
                    .lineLimit(2)
                    .foregroundStyle(.secondary)
                    .invisible(nextMissing == next)
            }
        }
        .multilineTextAlignment(textAlignment)
    }

    static func words(_ current: String, by singer: Singer?, missing: String?, countdown: ClosedRange<Date>?) -> Text {
        guard let countdown else { return Text(current, by: singer, missing: missing) }
        return Text("♪ \(Text(timerInterval: countdown, countsDown: true, showsHours: false))").monospacedDigit()
    }
}

/// Words that shrink to fit. A symbol doesn't shrink with the text it is in, and would push the last words out.
/// So with a singer's mark, smaller sizes are tried for both.
struct SungText: View {
    var text: Text
    var isMarked: Bool
    var hasGap: Bool
    var size: CGFloat
    var weight: Font.Weight
    var smallest: CGFloat

    var body: some View {
        if isMarked {
            ViewThatFits(in: .vertical) {
                ForEach(Array(stride(from: 1, through: smallest, by: -0.05)), id: \.self) { text(at: $0) }
            }
        } else {
            text(at: 1)
        }
    }

    private func text(at scale: CGFloat) -> some View {
        text.font(.system(size: size * scale, weight: weight, design: .rounded)).minimumScaleFactor(smallest / scale).gapLine(hasGap)
    }
}

extension Singer {
    /// Goes in front of a line. In one color, or the card's two whites would hide the number in its circle.
    var mark: Text { Text(Image(systemName: symbol).symbolRenderingMode(.monochrome)).accessibilityLabel(Text(name)) }
}

extension Text {
    /// A line with who sings it, if anybody is named, and with a gap for a word that is still missing. The view needs `gapLine`.
    init(_ words: String, by singer: Singer?, missing word: String? = nil) {
        var line = Text(words)
        let spoken = words.spoken(without: word)
        if let word, let gap = words.range(of: word, options: .backwards) {
            // The word itself, only not to be seen: nothing moves when it appears.
            let hidden = Text(words[gap]).foregroundStyle(.clear).customAttribute(Gap())
            line = Text("\(Text(words[..<gap.lowerBound]))\(hidden)\(Text(words[gap.upperBound...]))").accessibilityLabel(Text(verbatim: spoken))
        }
        if let singer { line = Text("\(singer.mark) \(line)").accessibilityLabel(Text(verbatim: "\(singer.name)\n\(spoken)")) }
        self = line
    }
}

/// The place of a missing word.
private struct Gap: TextAttribute {}

extension View {
    /// The line under a missing word. An underline would leave out letters such as "g" and "j", and give them away.
    /// Only for a line that misses a word, or did: asking for the layout makes words that shrink a hair wider.
    @ViewBuilder func gapLine(_ hasGap: Bool) -> some View {
        if hasGap {
            overlayPreferenceValue(Text.LayoutKey.self) { texts in
                GeometryReader { place in
                    Path { path in
                        for text in texts {
                            for line in text.layout {
                                // A word can be in two fonts, such as one for kanji and one for kana. It still gets one line.
                                let parts = line.filter { $0[Gap.self] != nil }.map(\.typographicBounds)
                                guard let first = parts.first else { continue }
                                let word = parts.dropFirst().reduce(first.rect) { $0.union($1.rect) }, origin = place[text.origin]
                                path.addRect(CGRect(x: origin.x + word.minX, y: origin.y + first.origin.y + first.descent * 0.4,
                                                    width: word.width, height: max(1, first.ascent * 0.08)))
                            }
                        }
                    }
                }
            }
        } else {
            self
        }
    }

    /// Keeps its place, for what would give a missing word away.
    @ViewBuilder func invisible(_ isInvisible: Bool) -> some View {
        if isInvisible { hidden() } else { self }
    }
}

extension View {
    /// Pushes a new lyric in from below while the old one moves up and fades, as when lyrics scroll.
    /// `words` is the text shown and nothing else, so that a pause or a new date doesn't push.
    func lyricPush(_ words: [String]) -> some View { LyricPush(words: words, content: self) }
}

private struct LyricPush<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var words: [String]
    var content: Content

    var body: some View {
        content
            .id(words)
            .transition(reduceMotion ? .opacity : .push(from: .bottom))
            .animation(.smooth(duration: 0.5), value: words)
    }
}

/// Song title and artist in one small line.
struct SongLine: View {
    var text: String
    var isPaused = false

    var body: some View {
        if !text.isEmpty {
            Label {
                Text(text).lineLimit(1)
            } icon: {
                Image(systemName: isPaused ? "pause.fill" : "music.note")
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge) // never larger than the lyrics
        }
    }
}

extension CoverTint {
    /// `strong`, for behind white text. A black and white cover has no color to show.
    var background: Color? {
        guard saturation > 0.1 else { return nil }
        let rgb = strong
        return Color(red: rgb[0], green: rgb[1], blue: rgb[2])
    }

    /// At a fixed brightness, so that text is as easy to read over any cover.
    func color(in scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hue: hue, saturation: saturation * 0.9, brightness: 0.17)
                        : Color(hue: hue, saturation: saturation * 0.1, brightness: 0.91)
    }
}

extension Double {
    /// "+0.3 s"
    var asDelay: String {
        formatted(.number.precision(.fractionLength(1)).sign(strategy: .always(includingZero: false))) + " s"
    }
}
