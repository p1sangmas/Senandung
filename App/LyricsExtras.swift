//  LyricsExtras.swift
//  Adds a translation and a pronunciation to the lyrics. Both are made on the phone.

import Foundation
import NaturalLanguage
import Translation
import UIKit

extension LyricsEngine {
    /// Starts again whenever the lyrics or the settings change.
    func loadExtras() {
        extras?.cancel()
        translationRequest = nil
        translationProblem = nil
        isTranslationPostponed = false
        guard snapshot.status == .synced else { return }

        let texts = snapshot.cues.map(\.text)
        let sounds = showsPronunciation ? Pronunciation.of(texts) : []
        setCues { index, cue in
            cue.pronunciation = sounds.isEmpty ? nil : sounds[index]
            cue.translation = nil
        }

        let target = Locale.Language(identifier: translateTo)
        guard !translateTo.isEmpty, let detected = NLLanguageRecognizer.dominantLanguage(for: texts.joined(separator: "\n")),
              case let source = Locale.Language(identifier: detected.rawValue), source.languageCode != target.languageCode
        else { return }
        guard secondLine == .translation || UIApplication.shared.applicationState != .background else {
            isTranslationPostponed = true
            return
        }
        extras = Task {
            let status = await LanguageAvailability().status(from: source, to: target)
            guard !Task.isCancelled else { return }
            if status == .unsupported {
                translationProblem = "Apple can't translate \(source.name) into \(target.name)."
                return
            }
            // This session also works while the phone is locked, but only with languages that are on it.
            if status == .installed,
               (try? await translate(with: TranslationSession(installedSource: source, target: target))) != nil { return }
            guard !Task.isCancelled else { return }
            // The app's screen has a session that can ask for the download.
            translationRequest = .init(source: source, target: target)
        }
    }

    func translateOnScreen(with session: TranslationSession) async {
        do {
            try await translate(with: session)
            translationRequest = nil
        } catch {
            guard !Task.isCancelled else { return }
            translationProblem = "These lyrics couldn't be translated." // `appBecameActive` tries again
        }
    }

    private func translate(with session: TranslationSession) async throws {
        let texts = snapshot.cues.map(\.text)
        let requests = texts.indices.filter { !texts[$0].isEmpty }.map {
            TranslationSession.Request(sourceText: texts[$0], clientIdentifier: String($0))
        }
        var translated: [Int: String] = [:]
        for response in try await session.translations(from: requests) {
            // Malay is sometimes taken for Indonesian, and comes back as it was.
            guard let index = response.clientIdentifier.flatMap(Int.init), response.targetText != texts[index] else { continue }
            translated[index] = response.targetText
        }
        try Task.checkCancellation()
        guard texts == snapshot.cues.map(\.text) else { return }
        setCues { index, cue in cue.translation = translated[index] }
    }
}

extension Locale.Language {
    /// In the phone's own language.
    var name: String { Locale.current.localizedString(forIdentifier: minimalIdentifier) ?? minimalIdentifier }
}
