import SwiftUI

struct ContentView: View {
    @ObservedObject var engine: LyricsEngine
    @ObservedObject var saver: PlaylistSaver
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.verticalSizeClass) private var height
    @AppStorage("keepsScreenOn") private var keepsScreenOn = true
    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable {
        case timing, versions, settings, trip
        var id: Self { self }
    }

    /// The phone on its side.
    private var isSingingAlong: Bool { height == .compact && engine.isRunning && !engine.snapshot.cues.isEmpty }
    private var needsScreenOn: Bool {
        scenePhase == .active && (saver.isRunning || engine.isTiming || keepsScreenOn && engine.snapshot.isPlaying && engine.snapshot.status == .synced)
    }

    var body: some View {
        NavigationStack {
            Group {
                if !engine.isRunning {
                    StartView(engine: engine) { sheet = .trip }
                } else if isSingingAlong {
                    SingAlongView(engine: engine)
                } else if engine.snapshot.cues.isEmpty {
                    message
                } else {
                    // A new song or version starts afresh, at its current line. A translation doesn't.
                    LyricsList(engine: engine, cues: engine.snapshot.cues, isCovered: sheet != nil)
                        .id(engine.snapshot.cues.map(\.start))
                        .scrollEdgeEffectStyle(.soft, for: .all)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaBar(edge: .bottom) { if engine.isRunning, !isSingingAlong { bottomBar } }
            .background { background.ignoresSafeArea() }
            .toolbar { if engine.isRunning { menu } else { settingsButton } }
            .toolbarVisibility(isSingingAlong ? .hidden : .automatic, for: .navigationBar)
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .timing: TimingView(engine: engine)
                case .versions: VersionsView(engine: engine)
                case .settings: SettingsView(engine: engine, saver: saver)
                case .trip: if let trip = engine.trip { TripView(trip: trip, isGoingOn: engine.isTripGoingOn) }
                }
            }
        }
        .onChange(of: needsScreenOn, initial: true) { UIApplication.shared.isIdleTimerDisabled = needsScreenOn }
    }

    private var background: Color {
        engine.snapshot.tint?.color(in: scheme) ?? Color(uiColor: .systemBackground)
    }

    private var settingsButton: some View {
        Button("Settings", systemImage: "slider.horizontal.3") { sheet = .settings }
    }

    private var menu: some View {
        Menu("More", systemImage: "ellipsis") {
            if !engine.snapshot.title.isEmpty {
                Button("Adjust Timing…", systemImage: "metronome") { sheet = .timing }
                Button("Wrong Lyrics?", systemImage: "text.magnifyingglass") { sheet = .versions }
            }
            if engine.trip != nil { Button("Last Trip", systemImage: "car") { sheet = .trip } }
            settingsButton
            Divider()
            Button("Turn Off Lyrics", systemImage: "xmark") { Task { await engine.stop() } }
        }
    }

    private var message: some View {
        ContentUnavailableView {
            Label(engine.snapshot.status.message, systemImage: "quote.bubble")
        } actions: {
            if [.notFound, .unsynced, .off].contains(engine.snapshot.status) {
                Button("Choose Lyrics…") { sheet = .versions }
                    .buttonStyle(.glass)
                    .controlSize(.large)
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            if let problem = engine.problem { ProblemNote(problem: problem) { engine.problem = nil } }
            if !engine.snapshot.title.isEmpty { NowPlayingBar(engine: engine) }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

/// Shown while lyrics are off: what the app does, and the one thing to do.
private struct StartView: View {
    @ObservedObject var engine: LyricsEngine
    var showTrip: () -> Void

    var body: some View {
        // Scrolls, because the largest text sizes need more than one screen.
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "quote.bubble.fill").font(.system(size: 56)).foregroundStyle(.tint)
                    .offset(x: -6) // the symbol has a margin of its own
                    .padding(.bottom, 12).accessibilityHidden(true)
                Text("Sing along with Apple Music")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text("Play a song, then start the lyrics. You can lock your iPhone after that.")
                    .foregroundStyle(Color.quiet)
                if let problem = engine.problem { ProblemNote(problem: problem) }
                Button { Task { await engine.start() } } label: {
                    Text("Start Lyrics").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.glassProminent)
                .padding(.top, 12)
                if engine.trip != nil {
                    Button(action: showTrip) {
                        Text("Last Trip").font(.headline).frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding(24)
        }
        .defaultScrollAnchor(.bottom)
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct ProblemNote: View {
    var problem: LyricsProblem
    var dismiss: (() -> Void)?
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(problem.message)
                if problem.isFixedInSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open Settings") { openURL(url) }.fontWeight(.semibold)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let dismiss {
                Button("Dismiss", systemImage: "xmark", action: dismiss)
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                    .padding(-12)
            }
        }
        .font(.subheadline)
        .padding(16)
        .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 26))
    }
}

/// Which song it is, and pause, within reach of the thumb.
private struct NowPlayingBar: View {
    @ObservedObject var engine: LyricsEngine

    var body: some View {
        HStack(spacing: 12) {
            if let cover = engine.cover {
                Image(uiImage: cover).resizable().scaledToFill()
                    .frame(width: 42, height: 42).clipShape(.circle).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(engine.snapshot.title).font(.subheadline.weight(.semibold))
                Text(engine.snapshot.artist).font(.footnote).foregroundStyle(Color.quiet)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(engine.snapshot.isPlaying ? "Pause" : "Play",
                   systemImage: engine.snapshot.isPlaying ? "pause.fill" : "play.fill", action: engine.togglePlayback)
                .labelStyle(.iconOnly)
                .font(.title3)
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .padding(.vertical, 9)
        .padding(.leading, engine.cover == nil ? 22 : 10)
        .padding(.trailing, 9)
        .glassEffect(.regular, in: .capsule)
    }
}

/// Changes the timing while the lyrics go on behind it.
private struct TimingView: View {
    @ObservedObject var engine: LyricsEngine
    @Environment(\.dismiss) private var dismiss
    @State private var isForSong = true
    @ScaledMetric private var height = 250

    private var seconds: Double { isForSong ? engine.songDelay : engine.delays[engine.output] ?? 0 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Picker("Applies to", selection: $isForSong) {
                        Text("This Song").tag(true)
                        Text(engine.output.rawValue).tag(false)
                    }
                    .pickerStyle(.segmented)
                    // Below each other at the largest text sizes, where the words would break.
                    ViewThatFits(in: .horizontal) {
                        HStack { step("Earlier", by: -0.1); value; step("Later", by: 0.1) }
                        VStack { value; step("Earlier", by: -0.1); step("Later", by: 0.1) }
                    }
                    Text("Tap until the words match the voice.").font(.footnote).foregroundStyle(Color.quiet)
                }
                .padding(.horizontal, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("Timing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done", role: .confirm) { dismiss() } }
        }
        .presentationDetents([.height(height)])
        .presentationBackgroundInteraction(.enabled)
    }

    private var value: some View {
        Text(seconds.asDelay)
            .font(.system(.title, design: .rounded, weight: .bold)).monospacedDigit()
            .fixedSize()
            .frame(minWidth: 96)
            .contentTransition(.numericText(value: seconds))
    }

    private func step(_ name: LocalizedStringKey, by change: Double) -> some View {
        Button {
            withAnimation(.snappy) {
                if isForSong {
                    engine.setSongDelay(seconds + change)
                } else {
                    engine.setDelay(seconds + change, for: engine.output)
                }
            }
        } label: {
            Text(name).font(.headline).lineLimit(1).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .tint(.primary)
        .buttonRepeatBehavior(.enabled)
    }
}

/// The other lyrics that LRCLIB has for this song.
private struct VersionsView: View {
    @ObservedObject var engine: LyricsEngine
    @Environment(\.dismiss) private var dismiss
    @State private var versions: [LyricsVersion]?
    @State private var hasFailed = false
    @State private var attempt = 0
    @State private var hasOwn = false
    @State private var detent = PresentationDetent.medium

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let versions {
                        ForEach(versions) { version in
                            row(version.firstLine, detail: "\(version.album) · \(version.duration.asLength)", id: version.id)
                        }
                        if versions.isEmpty { Text("LRCLIB has no synced lyrics for this song.").foregroundStyle(Color.quiet) }
                    } else if hasFailed {
                        Button("Can't reach the lyrics service. Try Again") { attempt += 1 }
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                } header: {
                    if engine.snapshot.duration > 0 {
                        Text("Your song is \(engine.snapshot.duration.asLength) long. The closest match is first.")
                            .textCase(nil).foregroundStyle(Color.quiet)
                    }
                }
                if let song = engine.song {
                    Section {
                        if hasOwn { row("Your Own Lyrics", id: LyricsVersion.own) }
                        NavigationLink(hasOwn ? "Change Your Lyrics…" : "Add Your Own Lyrics…") {
                            OwnLyricsView(engine: engine, song: song).onAppear { detent = .large }
                        }
                    }
                }
                Section {
                    row("Turn Off Lyrics for This Song", id: LyricsVersion.off)
                    if engine.isVersionChosen { Button("Choose Automatically") { engine.choose(nil) }.foregroundStyle(Color.primary) }
                }
            }
            .navigationTitle("Choose Lyrics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done", role: .confirm) { dismiss() } }
        }
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        // Also when the next song starts while this is open.
        .task(id: "\(attempt)|\(engine.snapshot.songLine)") {
            versions = nil
            hasFailed = false
            do { versions = try await engine.versions() } catch { hasFailed = !Task.isCancelled }
        }
        .task(id: "\(engine.versionID ?? 0)|\(engine.snapshot.songLine)") {
            guard let song = engine.song else { return hasOwn = false }
            hasOwn = await engine.service.ownLyrics(for: song) != nil
        }
    }

    private func row(_ title: String, detail: String? = nil, id: Int) -> some View {
        let isChosen = engine.versionID == id
        return Button { engine.choose(id) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Color.primary)
                    if let detail { Text(detail).font(.footnote).foregroundStyle(Color.quiet) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isChosen { Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true) }
            }
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension Double {
    /// "4:12"
    var asLength: String { Duration.seconds(self).formatted(.time(pattern: .minuteSecond)) }
}

extension Color {
    /// For small text on glass or on a tint, where the system's secondary colour is too faint to read.
    static let quiet = Color.primary.opacity(0.9)
}

extension CoverTint {
    /// The strongest color of the cover. The average of all of it is a grey for most covers.
    init?(_ cover: UIImage) {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let image = cover.cgImage,
              let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        // Twelve groups of similar hues. Colorful pixels count for more, and greys not at all.
        var groups = [(red: CGFloat, green: CGFloat, blue: CGFloat, weight: CGFloat)](repeating: (0, 0, 0, 0), count: 12)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let red = CGFloat(pixels[i]) / 255, green = CGFloat(pixels[i + 1]) / 255, blue = CGFloat(pixels[i + 2]) / 255
            let weight = (max(red, green, blue) - min(red, green, blue)).squareRoot()
            guard weight > 0.28 else { continue }
            var hue: CGFloat = 0
            UIColor(red: red, green: green, blue: blue, alpha: 1).getHue(&hue, saturation: nil, brightness: nil, alpha: nil)
            let group = Int(hue * 12) % 12
            groups[group].red += red * weight
            groups[group].green += green * weight
            groups[group].blue += blue * weight
            groups[group].weight += weight
        }
        guard let best = groups.max(by: { $0.weight < $1.weight }), best.weight > 0.02 * CGFloat(side * side) else {
            self.init(hue: 0, saturation: 0) // black and white
            return
        }
        var hue: CGFloat = 0, saturation: CGFloat = 0
        UIColor(red: best.red / best.weight, green: best.green / best.weight, blue: best.blue / best.weight, alpha: 1)
            .getHue(&hue, saturation: &saturation, brightness: nil, alpha: nil)
        self.init(hue: hue, saturation: saturation)
    }
}
