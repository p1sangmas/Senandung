//  Pronunciation.swift
//  Writes Korean, Japanese and Chinese lyrics in Latin letters, to sing along without reading the script.
//  Foundation only, so this logic can be tested without a phone.

import Foundation

enum Pronunciation {
    /// One entry per lyric; nil where there is nothing to add. Takes the whole song, because Japanese and
    /// Chinese share characters: any kana in the song means that all of it is Japanese.
    static func of(_ lyrics: [String]) -> [String?] {
        let isJapanese = lyrics.contains { $0.unicodeScalars.contains(where: isKana) }
        let foreign = lyrics.map { $0.split(separator: "\n").map { $0.unicodeScalars.contains { isKana($0) || isHangul($0) || isHan($0) } } }
        // Some lyrics bring their own, as another line with the same time.
        let mixed = foreign.filter { $0.contains(true) && $0.contains(false) }.count
        guard mixed * 2 <= foreign.filter({ $0.contains(true) }).count else { return lyrics.map { _ in nil } }
        return zip(lyrics, foreign).map { text, isForeign in
            guard isForeign.contains(true) else { return nil }
            return zip(text.split(separator: "\n").map(String.init), isForeign)
                .map { $1 ? latin($0, isJapanese: isJapanese) : $0 }.joined(separator: "\n")
        }
    }

    private static func isKana(_ c: Unicode.Scalar) -> Bool { (0x3041...0x30FA).contains(c.value) }
    private static func isHangul(_ c: Unicode.Scalar) -> Bool { (0xAC00...0xD7A3).contains(c.value) }
    private static func isHan(_ c: Unicode.Scalar) -> Bool { (0x3400...0x9FFF).contains(c.value) }

    private static func latin(_ line: String, isJapanese: Bool) -> String {
        let isKorean = line.unicodeScalars.contains(where: isHangul)
        let locale = Locale(identifier: isKorean ? "ko" : isJapanese ? "ja" : "zh")
        let tokenizer = CFStringTokenizerCreate(nil, line as CFString, CFRangeMake(0, line.utf16.count),
                                                kCFStringTokenizerUnitWordBoundary, locale as CFLocale)
        var result = ""
        while CFStringTokenizerAdvanceToNextToken(tokenizer) != [] {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            let word = (line as NSString).substring(with: NSRange(location: range.location, length: range.length))
            var sound = CFStringTokenizerCopyCurrentTokenAttribute(tokenizer, kCFStringTokenizerAttributeLatinTranscription)
                as? String ?? word
            // As particles, these three are not said the way they are written.
            if isJapanese { sound = ["は": "wa", "を": "o", "へ": "e"][word] ?? sound }
            let isWord = word.contains { $0.isLetter || $0.isNumber }
            if isWord, let last = result.last, last.isLetter || last.isNumber || ",.!?、。，！？".contains(last) { result += " " }
            result += sound
        }
        // Apple writes ㄹ as "l" everywhere, but before a vowel it sounds like "r": saranghae.
        if isKorean { result = result.replacingOccurrences(of: "(?<!l)l(?=[aeiouwy])", with: "r", options: .regularExpression) }
        return result.trimmingCharacters(in: .whitespaces)
    }
}
