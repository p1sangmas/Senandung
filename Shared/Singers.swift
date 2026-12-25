//  Singers.swift (app + widget)
//  "Everybody Sings": who sings each line, worked out from the lyrics alone.
//  Foundation only, so this logic can be tested without a phone.

import Foundation

enum Singer: String, Codable {
    case first, second, everybody

    var name: String {
        switch self {
        case .first: return "Singer 1"
        case .second: return "Singer 2"
        case .everybody: return "Everybody"
        }
    }

    /// Different shapes, as the Lock Screen widget has only one color.
    var symbol: String {
        switch self {
        case .first: return "1.circle.fill"
        case .second: return "2.circle.fill"
        case .everybody: return "person.3.fill"
        }
    }

    /// One entry per cue; nil where there is nothing to sing. Two singers take turns of two cues, and the
    /// chorus is for everybody. A chorus or a gap ends a turn, however short it was.
    static func of(_ lyrics: [String]) -> [Singer?] {
        let lines = lyrics.map { $0.split(separator: "\n").map(comparable).filter { !$0.isEmpty } }
        let sung = lines.indices.filter { !lines[$0].isEmpty }
        let chorus = Set(zip(sung, isChorus(sung.map { lines[$0] })).filter(\.1).map(\.0))
        var singer = Singer.first, turn = 0
        return lines.indices.map { index in
            let isVerse = !lines[index].isEmpty && !chorus.contains(index)
            if turn == 2 || turn > 0 && !isVerse {
                singer = singer == .first ? .second : .first
                turn = 0
            }
            if isVerse { turn += 1 }
            return isVerse ? singer : chorus.contains(index) ? .everybody : nil
        }
    }

    /// For each cue, given as its lines. The chorus is what comes back word for word, two different lines in a
    /// row. It looks at lines, as a cue may join two of them, and not the same two each time.
    private static func isChorus(_ cues: [[String]]) -> [Bool] {
        let lines = Array(cues.joined())
        var pairs: [[String]: Int] = [:]
        for (line, next) in zip(lines, lines.dropFirst()) where line != next { pairs[[line, next], default: 0] += 1 }
        let returning = Set(pairs.filter { $0.value > 1 }.keys.joined())
        // Less is only a line that comes back, and more is a song without verses.
        let share = Double(lines.filter(returning.contains).count) / Double(max(lines.count, 1))
        guard (0.12...0.75).contains(share) else { return cues.map { _ in false } }

        var result = cues.map { $0.filter(returning.contains).count * 2 >= $0.count }
        // Nobody sings one line alone in the middle of a chorus, unless the whole song goes like that: a call and its answer.
        let filled = result.indices.map { result[$0] || result[max($0 - 1, 0)] && result[min($0 + 1, result.count - 1)] }
        if Double(filled.filter(\.self).count) / Double(filled.count) <= 0.85 { result = filled }
        // And everybody doesn't join in for only one line.
        let joined = [false] + result + [false]
        for index in result.indices where !joined[index] && !joined[index + 2] { result[index] = false }
        return result
    }

    /// Without what differs from one writer to the next: capitals, punctuation and spaces.
    private static func comparable(_ line: Substring) -> String {
        line.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}
