//  Blanks.swift (app + widget)
//  "Finish the Line": some lines leave out their last word until everybody has shouted it.
//  Foundation only, so this logic can be tested without a phone.

import Foundation

struct Blank: Codable, Hashable {
    /// The last word of the cue. Only punctuation follows it.
    var word: String
    /// The position in the song at which it appears.
    var until: TimeInterval

    /// Long enough to read a word before the line is over.
    static let shown: TimeInterval = 1.2
    /// iOS draws a widget about once a second, and skips what comes and goes in between. The word comes earlier
    /// there, so that it can be seen for as long as a short line.
    static let headStart = CueBuilder.minimumDuration - shown
    /// The word is one more update. With this, neither the card nor the widget changes faster than for two short lines.
    static let minimumDuration = 2 * CueBuilder.minimumDuration

    /// One entry per cue, the same each time: at most every third line with words.
    static func of(_ cues: [LyricCue], duration: TimeInterval) -> [Blank?] {
        let lines = cues.map { $0.text.split(separator: "\n").map(words) }
        let sung = cues.indices.filter { !cues[$0].isInstrumental }
        let lengths = cues.indices.map { ($0 + 1 < cues.count ? cues[$0 + 1].start : duration) - cues[$0].start }
        // Bytes, because a Chinese or Korean character takes three, and about as long to sing as three letters.
        let paces = sung.map { lengths[$0] / Double(cues[$0].text.utf8.count) }.sorted()
        // In nearly every cue a second line? Then it is a translation, which would give the word away.
        let isTranslated = sung.filter { lines[$0].count > 1 }.count * 5 > sung.count * 4

        var result = [Blank?](repeating: nil, count: cues.count), free = 0
        for (n, index) in sung.enumerated() where n >= free && lengths[index] >= minimumDuration {
            let cue = lines[index]
            guard cue.count == 1 || cue.count == 2 && !isTranslated && isLatin(cue[0]) == isLatin(cue[1]),
                  let word = cue.last?.last, cue.last!.count > 1, isFun(word) else { continue }
            // The word must not be on show in another line. No screen has room for more, or hardly.
            let around = sung[max(n - 3, 0)...min(n + 8, sung.count - 1)].flatMap { lines[$0].joined() }
            guard around.filter({ $0.lowercased() == word.lowercased() }).count == 1 else { continue }
            // Nobody knows when a word is sung. The line probably is over after its share of the song's usual pace,
            // however long the break after it.
            let singing = max(Double(cues[index].text.utf8.count) * paces[paces.count / 2], CueBuilder.minimumDuration + headStart)
            result[index] = Blank(word: word, until: cues[index].start + min(singing, lengths[index] - shown))
            free = n + 3
        }
        return result
    }

    /// iOS also finds them where no spaces are, as in Japanese.
    private static func words(_ line: Substring) -> [String] {
        let line = String(line)
        var words: [String] = [], end = line.startIndex
        line.enumerateSubstrings(in: end..., options: .byWords) { word, range, _, _ in
            // "satu-satu" is one word.
            if let last = words.last, line[end..<range.lowerBound] == "-" { words[words.count - 1] = "\(last)-\(word!)" } else { words.append(word!) }
            end = range.upperBound
        }
        return words
    }

    /// Not "la", "ooh", "1999", or what is left of a Japanese verb.
    private static func isFun(_ word: String) -> Bool {
        // Chinese and Korean say more with a character.
        Set(word.lowercased().filter(\.isLetter)).count >= (word.unicodeScalars.contains { $0.value >= 0x3400 } ? 2 : 3)
    }

    private static func isLatin(_ words: [String]) -> Bool {
        !words.joined().unicodeScalars.contains { $0.properties.isAlphabetic && $0.value >= 0x370 }
    }
}

extension String {
    /// For VoiceOver, which must not tell the word either.
    func spoken(without word: String?) -> String {
        guard let word, let range = range(of: word, options: .backwards) else { return self }
        return replacingCharacters(in: range, with: "blank")
    }
}
