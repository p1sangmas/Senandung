//  PlaylistsView.swift
//  Saves the lyrics of a whole playlist, for a drive without a signal.

import MediaPlayer
import SwiftUI

struct Playlist: Identifiable {
    var id: UInt64
    var name: String
    var songs: [SongQuery]

    static func all() -> [Playlist] {
        (MPMediaQuery.playlists().collections ?? []).compactMap { $0 as? MPMediaPlaylist }.map { list in
            Playlist(id: list.persistentID, name: list.name ?? "", songs: list.items.map(SongQuery.init))
        }
        .filter { !$0.songs.isEmpty }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

extension SongQuery {
    init(_ item: MPMediaItem) {
        self.init(title: item.title ?? "", artist: item.artist ?? "", album: item.albumTitle ?? "",
                  duration: item.playbackDuration)
    }
}

/// Goes on when the person leaves the screen. Songs that are saved already are skipped.
@MainActor
final class PlaylistSaver: ObservableObject {
    /// The playlist that the rest is about.
    @Published private(set) var playlist: Playlist?
    @Published private(set) var isRunning = false
    @Published private(set) var checked = 0
    @Published private(set) var missing: [SongQuery] = []
    @Published private(set) var isOffline = false
    private let service: LyricsService
    private var task: Task<Void, Never>?

    init(service: LyricsService) { self.service = service }

    func save(_ playlist: Playlist) {
        task?.cancel()
        self.playlist = playlist
        isRunning = true
        isOffline = false
        checked = 0
        missing = []
        task = Task { [service] in
            // One after another: LRCLIB is free, and shared by everybody.
            for song in playlist.songs {
                // LRCLIB may ask for a break of a minute, and up to 30 % is added to that.
                let status = await service.isSaved(song) ? .synced : await service.lyrics(for: song, patience: .seconds(80)).status
                guard !Task.isCancelled else { return }
                if status == .offline {
                    isOffline = true
                    break
                }
                checked += 1
                if ![.synced, .instrumental].contains(status) { missing.append(song) }
            }
            isRunning = false
        }
    }

    func stop() {
        task?.cancel()
        isRunning = false
    }
}

struct PlaylistsView: View {
    @ObservedObject var engine: LyricsEngine
    @ObservedObject var saver: PlaylistSaver
    @State private var playlists: [Playlist]?

    var body: some View {
        List {
            if let playlists {
                ForEach(playlists) { playlist in
                    NavigationLink {
                        PlaylistView(engine: engine, saver: saver, playlist: playlist)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(playlist.name)
                            Text("^[\(playlist.songs.count) song](inflect: true)").font(.footnote).foregroundStyle(Color.quiet)
                        }
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .overlay {
            if playlists?.isEmpty == true {
                ContentUnavailableView("No Playlists", systemImage: "music.note.list",
                                       description: Text("Playlists from your Apple Music library show here. Senandung needs access to Media & Apple Music."))
            }
        }
        .navigationTitle("Save for Offline")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard playlists == nil else { return }
            guard await engine.requestMusicAccess() else { return playlists = [] }
            // A big library takes a moment to read.
            playlists = await Task.detached { Playlist.all() }.value
        }
    }
}

private struct PlaylistView: View {
    let engine: LyricsEngine
    @ObservedObject var saver: PlaylistSaver
    var playlist: Playlist
    @State private var saved: Int?

    private var isCurrent: Bool { saver.playlist?.id == playlist.id }
    private var isSaving: Bool { isCurrent && saver.isRunning }

    var body: some View {
        List {
            Section {
                if isSaving {
                    ProgressView(value: Double(saver.checked), total: Double(playlist.songs.count)) {
                        Text("Checked \(saver.checked) of \(playlist.songs.count)").monospacedDigit()
                    }
                    Button("Stop", action: saver.stop).bold()
                } else {
                    if let saved { Text("\(saved) of \(playlist.songs.count) songs saved") }
                    if saved != playlist.songs.count { Button("Save Lyrics") { saver.save(playlist) }.bold() }
                }
            } footer: {
                if isCurrent, saver.isOffline {
                    Text("Can't reach the lyrics service. Songs that are saved already stay saved.")
                } else {
                    Text("Keep Senandung open until it's done. Saved lyrics show without a connection.")
                }
            }
            if isCurrent, !saver.missing.isEmpty {
                Section {
                    ForEach(saver.missing.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(saver.missing[index].title)
                            Text(saver.missing[index].artist).font(.footnote).foregroundStyle(Color.quiet)
                        }
                    }
                } header: {
                    Text("No Synced Lyrics")
                } footer: {
                    Text("Play one of these and choose Wrong Lyrics? to add your own.")
                }
            }
        }
        .navigationTitle(playlist.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: isSaving) {
            var count = 0
            for song in playlist.songs where await engine.service.isSaved(song) { count += 1 }
            saved = count
        }
    }
}
