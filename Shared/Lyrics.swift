//  Lyrics.swift (app + widget)
//  Parses LRC text and turns it into "cues": what the card shows, and from when.
//  Foundation only, so this logic can be tested without a phone.

import Foundation

struct LyricLine: Equatable {
    var time: TimeInterval
    /// Empty text marks an instrumental gap.
    var text: String
}

/// One state of the card. A cue may hold two short lines, so a card never has to change faster
/// than iOS is willing to redraw it. Lines that share a timestamp always share a cue.
struct LyricCue: Codable, Hashable {
    var start: TimeInterval
    var text: String
    /// Both are made on the phone, if the person wants them.
    var translation: String?
    var pronunciation: String?
    /// Only while Everybody Sings is on.
    var singer: Singer?
    /// Only while Finish the Line is on, and not in every cue.
    var blank: Blank?

    var isInstrumental: Bool { text.isEmpty }
}

enum LRCParser {
    /// Handles `[mm:ss.xx]`, `[mm:ss]`, `[mm:ss:xx]`, repeated timestamps on one line,
    /// `[offset:±ms]`, and strips word-level `<mm:ss.xx>` tags.
    static func parse(_ lrc: String) -> [LyricLine] {
        var offset: TimeInterval = 0
        var lines: [LyricLine] = []

        for raw in lrc.split(whereSeparator: \.isNewline) {
            var rest = raw.drop { $0 == " " || $0 == "\u{FEFF}" }
            var times: [TimeInterval] = []

            while rest.first == "[", let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let time = seconds(tag) {
                    times.append(time)
                } else if tag.lowercased().hasPrefix("offset:") {
                    let value = tag.dropFirst("offset:".count).trimmingCharacters(in: .whitespaces)
                    offset = (Double(value) ?? 0) / 1000
                } else if times.isEmpty == false {
                    break // "[00:10.00][Chorus] text": the second bracket is part of the lyric
                }
                rest = rest[rest.index(after: close)...]
            }
            guard !times.isEmpty else { continue }

            let text = stripWordTags(String(rest)).trimmingCharacters(in: .whitespaces)
            lines += times.map { LyricLine(time: $0, text: text) }
        }

        return lines
            .map { LyricLine(time: max(0, $0.time - offset), text: $0.text) }
            .enumerated()
            .sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }
            .map(\.element)
    }

    /// The lines to sing in pasted lyrics, without blanks and headings such as "[Chorus]".
    static func words(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !($0.hasPrefix("[") && $0.hasSuffix("]")) }
    }

    /// The other way round, for lyrics that the person has timed.
    static func text(from lines: [LyricLine]) -> String {
        lines.map { line in
            let hundredths = Int((line.time * 100).rounded())
            return String(format: "[%02d:%02d.%02d]", hundredths / 6000, hundredths / 100 % 60, hundredths % 100) + line.text
        }
        .joined(separator: "\n")
    }

    private static func seconds(_ tag: Substring) -> TimeInterval? {
        let parts = tag.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let minutes = Double(parts[0]), minutes >= 0,
              let secs = Double(parts[1].replacingOccurrences(of: ":", with: ".")), secs >= 0
        else { return nil }
        return minutes * 60 + secs
    }

    private static func stripWordTags(_ text: String) -> String {
        text.replacingOccurrences(of: "<[0-9]+:[0-9]+([.:][0-9]+)?>", with: "", options: .regularExpression)
    }
}

enum CueBuilder {
    /// Keeps cards readable, and Live Activity updates at a rate that iOS accepts.
    static let minimumDuration: TimeInterval = 2
    /// Shorter silences are not worth clearing the card for.
    static let minimumGap: TimeInterval = 4
    static let maximumMergedLength = 90

    static func cues(from lines: [LyricLine]) -> [LyricCue] {
        // 1. Drop blanks that last only a moment, and repeated blanks. Join lines that share a
        //    timestamp (translations, romanisation): of two cues with one start, only the last is seen.
        var kept: [LyricLine] = []
        for (index, line) in lines.enumerated() {
            if line.text.isEmpty {
                let next = lines[(index + 1)...].first { !$0.text.isEmpty }
                if let next, next.time - line.time < minimumGap { continue }
                if kept.last?.text.isEmpty == true || kept.last?.time == line.time { continue }
            }
            if let last = kept.last, last.time == line.time {
                kept[kept.count - 1].text += "\n" + line.text
            } else {
                kept.append(line)
            }
        }

        // 2. Join a line to the one before it when they are too close together, up to two lines.
        var cues: [LyricCue] = []
        for line in kept {
            if let last = cues.last, !last.text.isEmpty, !line.text.isEmpty,
               !last.text.contains("\n"), !line.text.contains("\n"),
               line.time - last.start < minimumDuration,
               last.text.count + line.text.count < maximumMergedLength {
                cues[cues.count - 1].text += "\n" + line.text
            } else {
                cues.append(LyricCue(start: line.time, text: line.text))
            }
        }
        return cues
    }
}

extension Array where Element == LyricCue {
    /// Index of the cue being sung at `time`, or nil before the first one.
    func index(at time: TimeInterval) -> Int? {
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            if self[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }

    /// The next cues with words, skipping instrumental gaps.
    func upcoming(after index: Int?, limit: Int) -> [LyricCue] {
        Array(self[((index ?? -1) + 1)...].lazy.filter { !$0.isInstrumental }.prefix(limit))
    }
}
