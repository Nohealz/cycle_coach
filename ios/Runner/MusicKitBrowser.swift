import Foundation
import MusicKit

/// Browse the same on-device library as the queue. The song inside an entry,
/// not the playlist entry ID or its position, identifies the recording.
actor MusicKitBrowser {
  private static let pageSize = 50
  private struct Snapshot {
    var songs: [MusicKit.Song]
    var tail: MusicItemCollection<MusicKit.Track>?
    let loaded: TimeInterval
  }

  private var snapshots: [String: Snapshot] = [:]
  private var thumbnails: [String: URL] = [:]

  struct Page {
    let songs: [MusicKit.Song]
    let lists: [MusicKit.Playlist]
    let more: Bool

    var result: [String: Any] {
      let rows: [[String: Any]] = songs.compactMap { song in
        let id = song.id.rawValue
        guard !id.isEmpty, id != "0", let seconds = song.duration,
              seconds.isFinite, seconds > 0 else { return nil }
        return ["id": id, "title": song.title, "artist": song.artistName,
                "album": song.albumTitle ?? "", "seconds": seconds,
                "rating": song.coachRating]
      }
      let names = lists.map { ["id": $0.id.rawValue, "name": $0.name] }
      return ["tracks": rows, "playlists": names, "more": more]
    }
  }

  func browse(query: String, playlistID: String?, offset: Int) async throws -> Page {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let limit = Self.pageSize
    var lists: [MusicKit.Playlist] = []
    let songs: [MusicKit.Song]
    if let playlistID {
      let matches = try await playlistSongs(
        playlistID, refresh: offset == 0 && term.isEmpty, minimum: offset + limit + 1
      ) { song in
        term.isEmpty || song.title.localizedCaseInsensitiveContains(term)
          || song.artistName.localizedCaseInsensitiveContains(term)
          || (song.albumTitle ?? "").localizedCaseInsensitiveContains(term)
      }
      songs = Array(matches.dropFirst(offset).prefix(limit + 1))
    } else {
      var request = MusicLibraryRequest<MusicKit.Song>()
      if !term.isEmpty { request.filter(text: term) }
      request.sort(by: \.title, ascending: true)
      request.offset = offset
      request.limit = limit + 1
      songs = Array(try await request.response().items)
      if offset == 0 && term.isEmpty {
        var menus = MusicLibraryRequest<MusicKit.Playlist>()
        menus.sort(by: \.name, ascending: true)
        let batchSize = 100
        menus.limit = batchSize
        while true {
          menus.offset = lists.count
          let batch = try await menus.response().items
          lists.append(contentsOf: batch)
          if batch.count < batchSize { break }
        }
      }
    }
    let visible = Array(songs.prefix(limit))
    for song in visible { rememberArtwork(song) }
    return Page(songs: visible, lists: lists, more: songs.count > limit)
  }

  // A playlist can include music that isn't separately saved in Songs.
  // Keep recent snapshots for paging and consecutive lookups during a check.
  private func playlistSongs(_ id: String, refresh: Bool, minimum: Int,
                             matching: (MusicKit.Song) -> Bool) async throws -> [MusicKit.Song] {
    let now = ProcessInfo.processInfo.systemUptime
    var snapshot: Snapshot
    if !refresh, let saved = snapshots[id], now - saved.loaded < 45 {
      snapshot = saved
    } else {
      snapshots[id] = nil
      var request = MusicLibraryRequest<MusicKit.Playlist>()
      request.filter(matching: \.id, equalTo: MusicItemID(id))
      guard let list = try await request.response().items.first(where: { $0.id.rawValue == id })
      else { throw TransportError.missing }
      let loaded = try await list.with([.tracks], preferredSource: .library)
      let first = loaded.tracks
      snapshot = Snapshot(songs: [], tail: first, loaded: now)
      if let first {
        for track in first {
          if case let .song(song) = track { snapshot.songs.append(song) }
        }
      }
    }
    // Cache unfiltered pages. Stop after one lookahead row or an exact match.
    var matches = snapshot.songs.filter(matching)
    while matches.count < minimum, let tail = snapshot.tail, tail.hasNextBatch {
      snapshot.tail = try await tail.nextBatch(limit: 100)
      guard let batch = snapshot.tail else { break }
      for track in batch {
        if case let .song(song) = track {
          snapshot.songs.append(song)
          if matching(song) { matches.append(song) }
        }
      }
    }
    // A newer refresh or a longer concurrent read may have finished first.
    if let other = snapshots[id],
       other.loaded > snapshot.loaded ||
       (other.loaded == snapshot.loaded && other.songs.count > snapshot.songs.count) {
      return matches
    }
    if snapshots[id] == nil, snapshots.count >= 2,
       let oldest = snapshots.min(by: { $0.value.loaded < $1.value.loaded }) {
      snapshots[oldest.key] = nil
    }
    snapshots[id] = snapshot
    return matches
  }

  func exactSong(in playlist: String, matching reference: LibraryRecording) async throws -> MusicKit.Song? {
    let matches = try await playlistSongs(playlist, refresh: false, minimum: 1) { song in
      song.id.rawValue == reference.lookupID && song.playParameters != nil
        && reference.identifies(LibraryRecording(song))
    }
    return matches.first
  }

  private func rememberArtwork(_ song: MusicKit.Song) {
    guard let url = song.artwork?.url(width: 96, height: 96) else { return }
    if thumbnails.count >= 512 { thumbnails.removeAll(keepingCapacity: true) }
    thumbnails[song.id.rawValue] = url
  }

  // Artwork requests are made only for visible tiles when artwork is enabled.
  // Only URLs returned by MusicKit are used. No URLs enter a saved class.
  func artwork(for id: String) async throws -> Data? {
    if thumbnails[id] == nil {
      var request = MusicLibraryRequest<MusicKit.Song>()
      request.filter(matching: \.id, equalTo: MusicItemID(id))
      if let song = try await request.response().items.first(where: { $0.id.rawValue == id }) {
        rememberArtwork(song)
      }
    }
    guard let url = thumbnails[id] else { return nil }
    if url.isFileURL { return try Data(contentsOf: url) }
    guard url.scheme == "https" else { return nil }
    let (data, response) = try await URLSession.shared.data(from: url)
    guard response.mimeType?.hasPrefix("image/") == true, data.count < 1024 * 1024 else { return nil }
    return data
  }
}

extension MusicKit.Song {
  var coachRating: String {
    switch contentRating {
    case .some(.explicit): return "Explicit"
    case .some(.clean): return "Clean"
    default: return "Unrated"
    }
  }
}
