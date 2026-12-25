//  OwnLyricsView.swift
//  For songs that LRCLIB doesn't have: paste the words, then tap along to set the timing.

import SwiftUI

struct OwnLyricsView: View {
    @ObservedObject var engine: LyricsEngine
    /// The song this was opened for. State, so that it stays the same when another one starts.
    @State private var song: SongQuery
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var savedText: String?
    /// What was typed and not saved, by `SongQuery.cacheKey`. iOS may close the app while the person looks up the words.
    @AppStorage("lyricsDrafts") private var drafts = Data()
    @State private var isTiming = false
    @State private var problem: String?

    init(engine: LyricsEngine, song: SongQuery) {
        self.engine = engine
        _song = State(initialValue: song)
    }

    private var lines: [String] { LRCParser.words(in: text) }
    private var isTimed: Bool { !LRCParser.parse(text).isEmpty }

    var body: some View {
        Form {
            Section {
                TextEditor(text: $text)
                    .frame(minHeight: 200)
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Paste the words here, one line for each line you sing.")
                                .foregroundStyle(.secondary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false)
                        }
                    }
                    .accessibilityLabel("Lyrics")
            } header: {
                Text(song.title).textCase(nil)
            } footer: {
                Text("Lyrics that already have times, such as [01:23.45], can be saved right away. They stay on this iPhone.")
            }
            Section {
                if isTimed {
                    Button("Save") { save(text) }.bold()
                } else {
                    Button("Set the Timing…") { isTiming = true }.bold().disabled(lines.isEmpty || engine.song != song)
                }
                if savedText != nil { Button("Delete Your Lyrics", role: .destructive) { save(nil) } }
            } footer: {
                if let problem {
                    Text(problem)
                } else if !isTimed, engine.song != song {
                    Text("Another song is playing. Play “\(song.title)” to set the timing.")
                } else if !isTimed {
                    Text("The song plays from the start, and you tap once for each line.")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Your Lyrics")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            savedText = await engine.service.ownLyrics(for: song)
            text = draft ?? savedText ?? ""
        }
        .onChange(of: text) { draft = text == savedText ?? "" ? nil : text }
        .fullScreenCover(isPresented: $isTiming) {
            TapTimingView(engine: engine, song: song, lines: lines) {
                text = LRCParser.text(from: $0) // so that no tapping is lost if saving fails
                save(text, isNewTiming: true)
            }
        }
    }

    private var draft: String? {
        get { (try? JSONDecoder().decode([String: String].self, from: drafts))?[song.cacheKey] }
        nonmutating set {
            var all = (try? JSONDecoder().decode([String: String].self, from: drafts)) ?? [:]
            all[song.cacheKey] = newValue
            drafts = (try? JSONEncoder().encode(all)) ?? drafts
        }
    }

    private func save(_ lrc: String?, isNewTiming: Bool = false) {
        Task {
            do {
                try await engine.saveOwnLyrics(lrc, for: song, isNewTiming: isNewTiming)
                draft = nil
                dismiss()
            } catch {
                problem = "Your lyrics couldn't be saved. Free up some space and try again."
            }
        }
    }
}

/// One tap for each line, while the song plays.
private struct TapTimingView: View {
    @ObservedObject var engine: LyricsEngine
    let song: SongQuery
    let lines: [String]
    let finish: ([LyricLine]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var timed: [LyricLine] = []
    @State private var isAskingToStop = false
    @State private var hasJumpedBack = false

    /// People tap a little after they hear a word. Lyrics had better be early than late.
    private static let reaction: TimeInterval = 0.2

    /// Breaks are in `timed` too, without words.
    private var count: Int { timed.filter { !$0.text.isEmpty }.count }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Text("Line \(min(count + 1, lines.count)) of \(lines.count)").font(.subheadline).monospacedDigit().foregroundStyle(Color.quiet)
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(lines.indices.dropFirst(count).prefix(3), id: \.self) { index in
                        Text(lines[index])
                            .font(.system(index == count ? .title : .title3, design: .rounded, weight: .bold))
                            .opacity(index == count ? 1 : 0.62)
                    }
                }
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if engine.song == song {
                    HStack {
                        Button("Undo", systemImage: "arrow.uturn.backward", action: undo).disabled(timed.isEmpty)
                        Spacer()
                        // Clears the last line during a solo.
                        Button("Music Only", systemImage: "music.note") { add("") }
                            .disabled(timed.last?.text.isEmpty ?? true)
                    }
                    .buttonStyle(.bordered).buttonBorderShape(.capsule).tint(.primary).controlSize(.large)
                    Button { add(lines[count]) } label: {
                        Text("Tap When This Line Starts").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 120)
                    }
                    .buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius: 28))
                    .disabled(count >= lines.count)
                    if hasJumpedBack { Text("The song started over. Tap Undo to go on from your last line.") }
                } else {
                    Text("The song changed before the last line. Play “\(song.title)” again, then tap Undo to go on from there.")
                }
            }
            .padding(24)
            .sensoryFeedback(.impact, trigger: timed.count)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { if timed.isEmpty { dismiss() } else { isAskingToStop = true } }
                        .confirmationDialog("Stop setting the timing?", isPresented: $isAskingToStop, titleVisibility: .visible) {
                            Button("Discard Timing", role: .destructive) { dismiss() }
                        } message: {
                            Text("Your words stay, but the lines you timed so far are lost.")
                        }
                }
            }
        }
        .onAppear {
            engine.isTiming = true
            engine.play(from: 0)
        }
        .onDisappear { engine.isTiming = false }
    }

    private func add(_ text: String) {
        let time = max(engine.heardPosition - Self.reaction, 0), last = timed.last?.time ?? 0
        // Repeat One: the song began again. Within a few seconds it is only a quick tap after Undo.
        hasJumpedBack = time < last - 4
        guard !hasJumpedBack else { return }
        timed.append(LyricLine(time: max(time, last), text: text))
        // By itself, before the next song can start.
        guard count == lines.count else { return }
        finish(timed)
        dismiss()
    }

    /// Goes back to a few seconds before the line, to hear it coming.
    private func undo() {
        guard let last = timed.popLast() else { return }
        hasJumpedBack = false
        engine.play(from: last.time - 3)
    }
}
