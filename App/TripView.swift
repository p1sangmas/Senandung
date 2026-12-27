//  TripView.swift
//  The recap of a drive: in the app, and as a picture to share.

import SwiftUI

/// Opens with the last trip. The others are one tap away.
struct TripView: View {
    @ObservedObject var engine: LyricsEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                if let trip = engine.trip {
                    TripRecap(trip: trip, title: "Last Trip", when: engine.isGoingOn(trip) ? "So far" : trip.day)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { NavigationLink("All Trips") { TripsView(engine: engine) } }
                ToolbarItem { Button("Done", role: .confirm) { dismiss() } }
            }
        }
        // All of them were deleted.
        .onChange(of: engine.trips.isEmpty) { dismiss() }
    }
}

struct TripRecap: View {
    var trip: Trip
    /// Also what the picture is called when somebody shares it.
    var title: String
    var when: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.verticalSizeClass) private var height

    var body: some View {
        ScrollView {
            // Next to each other when the phone is on its side.
            let layout = height == .compact ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
                                            : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
            layout {
                VStack(alignment: .leading, spacing: 16) {
                    Text(when).font(.subheadline).foregroundStyle(Color.quiet)
                    TripPage(trip: trip).frame(height: 150)
                }
                TripWords(trip: trip).fixedSize(horizontal: false, vertical: true)
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom) {
            let picture = TripPicture(trip: trip, title: title)
            ShareLink(item: picture, preview: SharePreview(title, image: picture)) {
                Text("Share Picture").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.glassProminent)
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
        }
        .background { (trip.tint?.color(in: scheme) ?? Color(uiColor: .systemBackground)).ignoresSafeArea() }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension Trip {
    var day: String { formatted(.dateTime.weekday(.wide).day().month(.wide)) }
    /// "38 min"
    var length: String {
        Duration.seconds(max(60, seconds)).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    /// With the year, unless it is this one.
    func formatted(_ style: Date.FormatStyle) -> String {
        date.formatted(Calendar.current.isDate(date, equalTo: .now, toGranularity: .year) ? style : style.year())
    }
}

private extension Trip {
    /// The color of the song that the recap is about.
    var tint: CoverTint? { topPlays.compactMap(\.tint).last }
}

/// The drive as a page of lyrics: a word for each song, as long as it was listened to. The top song is lit.
private struct TripPage: View {
    var trip: Trip

    var body: some View {
        Canvas { context, size in
            guard let top = trip.topPlays.first else { return }
            var pitch: CGFloat = 64
            while pitch > 3, words(pitch, size.width).last!.maxY > size.height { pitch -= 0.5 }
            for (play, word) in zip(trip.plays, words(pitch, size.width)) {
                let isLit = play.isSameSong(as: top)
                context.opacity = isLit ? 1 : 0.3
                context.fill(Capsule().path(in: word), with: isLit ? .style(.tint) : .foreground)
            }
        }
        .accessibilityHidden(true)
    }

    /// `pitch` is from one line to the next. The usual song gets the shape of a word, and lines break as in a text.
    private func words(_ pitch: CGFloat, _ width: CGFloat) -> [CGRect] {
        let height = pitch * 0.6, usual = trip.seconds / Double(trip.plays.count)
        var x: CGFloat = 0, y: CGFloat = 0
        return trip.plays.map { play in
            let length = min(max(height, pitch * 3.2 * play.seconds / usual), width)
            if x + length > width { (x, y) = (0, y + pitch) }
            defer { x += length + pitch - height }
            return CGRect(x: x, y: y, width: length, height: height)
        }
    }
}

private struct TripWords: View {
    var trip: Trip

    var body: some View {
        let top = trip.topPlays, count = trip.plays.count
        VStack(alignment: .leading, spacing: 4) {
            Text("^[\(count) song](inflect: true)\non one drive")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
            Text("\(trip.length) of music").opacity(0.82)
            Text(top.count > 1 ? "Most played, \(top.count) times" : count > 1 ? "Longest listen" : "And it was").opacity(0.82)
                .padding(.top, 18)
            Text(top.first?.title ?? "").font(.system(.title, design: .rounded, weight: .bold))
            Text(top.first?.artist ?? "").opacity(0.82)
        }
        .font(.system(.headline, design: .rounded))
    }
}

/// Made only when somebody shares it.
struct TripPicture: Transferable {
    var trip: Trip
    var title: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { try await $0.png() }.suggestedFileName { "\($0.title).png" }
    }

    /// 1080 x 1350 pixels.
    @MainActor func png() throws -> Data {
        let renderer = ImageRenderer(content: TripPoster(trip: trip).frame(width: 360, height: 450))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let png = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
        return png
    }
}

private struct TripPoster: View {
    var trip: Trip

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            TripPage(trip: trip).frame(minHeight: 60)
            TripWords(trip: trip).lineLimit(3).minimumScaleFactor(0.75).layoutPriority(1)
            Text("Senandung").font(.system(.footnote, design: .rounded, weight: .semibold))
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(.white)
        // Without a color from the cover it looks like the app's icon.
        .tint(trip.tint?.background == nil ? Color(.accent) : .white)
        .background(trip.tint?.background ?? Color(red: 0.13, green: 0.1, blue: 0.2))
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
    }
}
