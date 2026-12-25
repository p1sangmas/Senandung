import SwiftUI
import Translation

struct SettingsView: View {
    @ObservedObject var engine: LyricsEngine
    let saver: PlaylistSaver
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("keepsScreenOn") private var keepsScreenOn = true
    @State private var languages: [Locale.Language] = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(AudioOutput.allCases, id: \.self) { output in
                        let delay = engine.delays[output] ?? 0
                        Stepper {
                            let name = VStack(alignment: .leading) {
                                Text(output.rawValue).lineLimit(1).minimumScaleFactor(0.7)
                                if output == engine.output {
                                    Text("In use").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                            let value = Text(delay.asDelay).monospacedDigit().foregroundStyle(.secondary)
                            ViewThatFits(in: .horizontal) {
                                HStack { name; Spacer(); value }
                                VStack(alignment: .leading) { name; value }
                            }
                        } onIncrement: {
                            engine.setDelay(delay + 0.1, for: output)
                        } onDecrement: {
                            engine.setDelay(delay - 0.1, for: output)
                        }
                        .accessibilityValue(delay.asDelay)
                    }
                } header: {
                    Text("Lyric Delay")
                } footer: {
                    Text("Raise it if lyrics come before the voice. For one song only, use Adjust Timing in the lyrics' menu.")
                }
                Section {
                    NavigationLink("Save Lyrics for a Playlist") { PlaylistsView(engine: engine, saver: saver) }
                } footer: {
                    Text("Gets all its lyrics now, for when you have no signal.")
                }
                Section {
                    Picker("Translate Into", selection: $engine.translateTo) {
                        Text("Off").tag("")
                        ForEach(languages, id: \.minimalIdentifier) { Text($0.name).tag($0.minimalIdentifier) }
                    }
                    Toggle("Show Pronunciation", isOn: $engine.showsPronunciation)
                    if !engine.translateTo.isEmpty || engine.showsPronunciation {
                        Picker("Card and Widget", selection: $engine.secondLine) {
                            ForEach(SecondLine.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                        }
                    }
                } header: {
                    Text("Under Each Line")
                } footer: {
                    Text("Both are made on your iPhone, which may ask to download a language first. Pronunciation writes Korean, Japanese and Chinese in Latin letters. The card and the widget have room for one of them, or for the next line.")
                }
                Section {
                    Toggle("Everybody Sings", isOn: $engine.everybodySings)
                    Toggle("Finish the Line", isOn: $engine.finishTheLine)
                } footer: {
                    Text("Everybody Sings shows whose turn it is: \(Singer.first.mark), \(Singer.second.mark) or everybody \(Singer.everybody.mark). Finish the Line leaves out a word now and then. Shout it before it appears. In a car, lyrics are for passengers.")
                        .accessibilityLabel("Everybody Sings shows whose turn it is: Singer 1, Singer 2 or everybody. Finish the Line leaves out a word now and then. Shout it before it appears. In a car, lyrics are for passengers.")
                }
                Section {
                    Toggle("Keep Screen On", isOn: $keepsScreenOn)
                } footer: {
                    Text("While lyrics play in the app. Turn your iPhone on its side for very large lyrics; Portrait Orientation Lock must be off.")
                }
                Section {
                    Toggle("Notice Pauses When Locked", isOn: $engine.detectsPauseWhenLocked)
                } footer: {
                    Text("Turn this off if lyrics stop on a locked phone while the music plays on.")
                }
                if engine.isRunning { status }
                Section {
                    Text("Lyrics come from LRCLIB, a free community database.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done", role: .confirm) { dismiss() } }
            .task {
                // Nothing announces when the sound or the location stops, so look again now and then.
                while (try? await Task.sleep(for: .seconds(1))) != nil { engine.objectWillChange.send() }
            }
            .task {
                languages = await LanguageAvailability().supportedLanguages
                    // Without "English (Ireland)" and the like. Arabic and Chinese do differ by region.
                    .filter { !$0.minimalIdentifier.contains("-") || [.arabic, .chinese].contains($0.languageCode) }
                    .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
            }
        }
    }

    private var status: some View {
        Section("Status") {
            ForEach(engine.diagnostics, id: \.name) { item in
                LabeledContent {
                    Image(systemName: item.isGood ? "checkmark" : "exclamationmark.triangle")
                        .fontWeight(.semibold)
                        .foregroundStyle(item.isGood ? Color.green : Color.orange)
                        .accessibilityLabel(item.isGood ? "On" : "Off")
                } label: {
                    Text(item.name)
                    if !item.isGood { Text(item.fix) }
                }
            }
            if engine.diagnostics.contains(where: { !$0.isGood }), let url = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") { openURL(url) }
            }
        }
    }
}
