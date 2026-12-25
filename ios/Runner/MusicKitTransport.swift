import AVFoundation
import Flutter
import Foundation
import MusicKit

enum TransportError: String, Error {
  case missing, unplayable, ambiguous, changed, cancelled
  case noMatch = "no_match"
  case differentRecording = "different_recording"
  case lookupFailed = "lookup_failed"
  case selectionMissing = "selection_missing"
}

/// Keep the picked recording separate from the class occurrence and theme.
/// A MediaPlayer ID can stop resolving even while the song is in MusicKit.
struct LibraryRecording: Hashable {
  let id: String
  let title: String
  let artist: String
  let album: String
  let seconds: TimeInterval
  // The MusicKit browser and explicit copy chooser pin a specific recording.
  // Only system picker and legacy rows may fall back to a unique metadata match.
  var selectedID: String? = nil
  var playlistID: String? = nil
  var rating: String? = nil
  var lookupID: String { selectedID ?? id }

  private func normalized(_ text: String) -> String {
    text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
  }

  private func sameLength(_ other: LibraryRecording) -> Bool {
    other.seconds > 0 && abs(other.seconds - seconds) < 1.5
  }

  // A verified library ID can survive an album label change. Never rely on
  // the ID alone if another song has taken its place.
  func identifies(_ other: LibraryRecording) -> Bool {
    lookupID == other.id && sameLength(other)
      && (rating == nil || other.rating == nil || rating == other.rating)
      && (title == "Untitled" || normalized(title) == normalized(other.title))
      && (artist == "Unknown artist" || normalized(artist) == normalized(other.artist))
  }

  func matchesMetadata(_ other: LibraryRecording) -> Bool {
    !title.isEmpty && title != "Untitled" && !artist.isEmpty && artist != "Unknown artist"
      && normalized(other.title) == normalized(title)
      && normalized(other.artist) == normalized(artist)
  }

  func matchesRecording(_ other: LibraryRecording) -> Bool {
    matchesMetadata(other) && sameLength(other)
      && (album.isEmpty || normalized(other.album) == normalized(album))
  }

  // Search can return a library ID more than once. Distinct IDs can represent
  // clean and explicit versions with the same album name and running time.
  func distinctMatches(in candidates: [LibraryRecording]) -> [Int] {
    var seen = Set<String>()
    return candidates.indices.filter { i in
      let item = candidates[i]
      guard matchesRecording(item) else { return false }
      return item.id.isEmpty || item.id == "0" || seen.insert(item.id).inserted
    }
  }

  func matchIndex(in candidates: [LibraryRecording]) throws -> Int {
    if let exact = candidates.firstIndex(where: identifies) { return exact }
    guard selectedID == nil else { throw TransportError.selectionMissing }
    let matches = distinctMatches(in: candidates)
    guard let index = matches.first else {
      if candidates.contains(where: matchesMetadata) { throw TransportError.differentRecording }
      throw TransportError.noMatch
    }
    guard matches.count == 1 else { throw TransportError.ambiguous }
    return index
  }
}

extension LibraryRecording {
  init(_ row: [String: Any]) throws {
    guard let id = row["id"] as? String, !id.isEmpty,
          let title = row["title"] as? String, let artist = row["artist"] as? String,
          let seconds = (row["seconds"] as? NSNumber)?.doubleValue, seconds.isFinite, seconds > 0
    else { throw TransportError.missing }
    self.init(id: id, title: title, artist: artist, album: row["album"] as? String ?? "", seconds: seconds)
    if let chosen = row["librarySongId"] as? String {
      guard !chosen.isEmpty, chosen != "0" else { throw TransportError.missing }
      selectedID = chosen
      playlistID = row["libraryPlaylistId"] as? String
      if let value = row["libraryRating"] as? String, value == "Clean" || value == "Explicit" {
        rating = value
      }
    }
  }

  init(_ song: MusicKit.Song) {
    self.init(id: song.id.rawValue, title: song.title, artist: song.artistName,
              album: song.albumTitle ?? "", seconds: song.duration ?? 0)
    if song.coachRating != "Unrated" { rating = song.coachRating }
  }
}

/// Only the chooser needs IDs. Diagnostics contain counts and status, never
/// raw error descriptions, account details, or a dump of the music library.
private struct LibraryFailure: Error {
  struct Copy {
    let id: String
    let album: String
    let seconds: Double
    let playable: Bool
    let rating: String
    let added: Double?

    init(_ song: MusicKit.Song) {
      let identifier = song.id.rawValue
      id = identifier
      album = song.albumTitle ?? ""
      seconds = song.duration ?? 0
      playable = song.playParameters != nil && !identifier.isEmpty && identifier != "0"
      rating = song.coachRating
      added = song.libraryAddedDate?.timeIntervalSince1970
    }

    var row: [String: Any] {
      var values: [String: Any] = ["id": id, "album": album, "seconds": seconds,
                                  "playable": playable, "rating": rating]
      if let added { values["added"] = added }
      return values
    }
  }

  let reason: TransportError
  let summary: String
  var copies: [Copy] = []
  var occurrence: String? = nil

  var details: [String: Any] {
    var result: [String: Any] = ["summary": summary, "copies": copies.map { $0.row }]
    if let occurrence { result["occurrence"] = occurrence }
    return result
  }
}

/// Only query the authorized on-device library, never the Apple Music catalog.
actor LibraryResolver {
  private let browser: MusicKitBrowser

  init(browser: MusicKitBrowser) {
    self.browser = browser
  }

  private var checked: [LibraryRecording: (song: MusicKit.Song, time: TimeInterval)] = [:]

  func song(_ reference: LibraryRecording, checking: Bool = false) async throws -> MusicKit.Song {
    let now = ProcessInfo.processInfo.systemUptime
    if !checking, let cached = checked[reference], now - cached.time < 60 { return cached.song }
    checked[reference] = nil
    let resolved = try await lookup(reference)
    if checked.count >= 256 { checked.removeAll(keepingCapacity: true) }
    checked[reference] = (resolved, now)
    return resolved
  }

  private func lookup(_ reference: LibraryRecording) async throws -> MusicKit.Song {
    var direct = MusicLibraryRequest<MusicKit.Song>()
    direct.filter(matching: \.id, equalTo: MusicItemID(reference.lookupID))
    let origin = reference.selectedID == nil ? "picker" : "chosen MusicKit copy"
    let status: String
    var directUnavailable = false
    do {
      let results = try await direct.response().items
      if let exact = results.first(where: {
        reference.identifies(LibraryRecording($0)) && $0.playParameters != nil
      }) {
        return exact
      }
      if results.contains(where: { reference.identifies(LibraryRecording($0)) }) {
        directUnavailable = true
        status = "matched without playback parameters"
      } else {
        status = results.isEmpty ? "no result" : "no exact match"
      }
    } catch {
      status = "failed (code \((error as NSError).code))"
    }

    var summary = "Direct lookup (\(origin)) - \(status)."
    if let playlist = reference.playlistID {
      do {
        if let song = try await browser.exactSong(in: playlist, matching: reference) {
          return song
        }
        summary += " No playable exact ID in playlist."
      } catch {
        summary += " Playlist unavailable."
      }
    }
    var lookup = MusicLibraryRequest<MusicKit.Song>()
    lookup.filter(text: reference.title)
    let songs: [MusicKit.Song]
    do {
      songs = Array(try await lookup.response().items)
    } catch {
      throw LibraryFailure(reason: .lookupFailed,
        summary: "\(summary) Title search failed (code \((error as NSError).code)).")
    }
    // Prefer the usable instance when the same ID appears repeatedly.
    let ordered = songs.filter { $0.playParameters != nil } + songs.filter { $0.playParameters == nil }
    let records = ordered.map { LibraryRecording($0) }
    do {
      // An inaccessible exact match is not consent to switch versions.
      // A search may still find a usable instance of the same library ID.
      if directUnavailable && !records.contains(where: reference.identifies) {
        throw TransportError.unplayable
      }
      let index = try reference.matchIndex(in: records)
      guard ordered[index].playParameters != nil else { throw TransportError.unplayable }
      return ordered[index]
    } catch let issue as TransportError {
      let matches = reference.distinctMatches(in: records)
      let count = records.filter(reference.matchesMetadata).count
      let detail = "Title results \(records.count), artist and title matches \(count), distinct recordings \(matches.count)."
      throw LibraryFailure(reason: issue, summary: "\(summary) \(detail)",
                           copies: matches.map { LibraryFailure.Copy(ordered[$0]) })
    }
  }
}

/// MusicKit owns the whole contiguous run, including any pre-workout loop.
/// Dart owns the section policy. No timers or Dart callbacks advance a native run.
@MainActor
final class MusicKitTransport {
  private let player = ApplicationMusicPlayer.shared
  private let browser = MusicKitBrowser()
  private lazy var resolver = LibraryResolver(browser: browser)
  private struct Track {
    let occurrence: String
    let duration: TimeInterval
  }
  private var tracks: [Track] = []
  private var generation = 0
  private var index = 0
  private var lastTime: TimeInterval = 0
  private var lastTick: TimeInterval?
  private var looping = false
  private var inClass = false
  private var previousAlerts: Bool?
  private var explicitPause = false

  func stop() {
    generation += 1
    if #available(iOS 18.0, *) { player.transition = .none }
    if !tracks.isEmpty {
      player.stop()
      player.queue = ApplicationMusicPlayer.Queue(for: [MusicKit.Song]())
    }
    restoreAlerts()
    tracks = []
    lastTick = nil
    lastTime = 0
    index = 0
    explicitPause = false
  }

  private func load(_ args: [String: Any]) async throws {
    stop()
    let ticket = generation
    guard let rows = args["tracks"] as? [[String: Any]],
          let start = args["start"] as? Int, rows.indices.contains(start)
    else { throw TransportError.missing }
    let (entries, ordered) = try await resolve(rows, ticket: ticket)
    tracks = ordered
    index = start
    looping = args["repeat"] as? Bool == true
    inClass = args["inClass"] as? Bool == true
    player.queue = ApplicationMusicPlayer.Queue(entries, startingAt: entries[start])
    player.state.shuffleMode = .off
    let repeatMode: MusicKit.MusicPlayer.RepeatMode = looping ? .all : .none
    player.state.repeatMode = repeatMode
    try await player.prepareToPlay()
    guard ticket == generation else { throw TransportError.cancelled }
    guard player.queue.entries.count == tracks.count else { throw TransportError.changed }
    player.playbackTime = 0
  }

  private func resolve(_ rows: [[String: Any]], ticket: Int) async throws
    -> ([MusicKit.MusicPlayer.Queue.Entry], [Track]) {
    var entries: [MusicKit.MusicPlayer.Queue.Entry] = []
    var ordered: [Track] = []
    var ids = Set<String>()
    for row in rows {
      guard let occurrence = row["occurrence"] as? String,
            !occurrence.isEmpty, ids.insert(occurrence).inserted else {
        throw TransportError.missing
      }
      let song: MusicKit.Song
      do {
        song = try await resolver.song(LibraryRecording(row))
      } catch var failure as LibraryFailure {
        failure.occurrence = occurrence
        throw failure
      }
      guard ticket == generation else { throw TransportError.cancelled }
      guard let duration = song.duration, duration > 0 else { throw TransportError.unplayable }
      entries.append(.init(song))
      ordered.append(Track(occurrence: occurrence, duration: duration))
    }
    return (entries, ordered)
  }

  private func disableRepeat() {
    player.state.repeatMode = MusicKit.MusicPlayer.RepeatMode.none
    looping = false
  }

  // MusicKit owns the mix. Keep the playing occurrence in the queue, then
  // ask for one transition. Never adjust the phone or output route volume.
  private func startWorkout(_ args: [String: Any]) async throws -> Bool {
    guard #available(iOS 18.0, *), inClass,
          let seconds = (args["seconds"] as? NSNumber)?.doubleValue,
          seconds.isFinite, seconds > 0, seconds <= 8,
          let rows = args["tracks"] as? [[String: Any]], !rows.isEmpty,
          player.state.playbackStatus == .playing,
          let current = player.queue.currentEntry else { return false }
    let ticket = generation
    let (entries, ordered) = try await resolve(rows, ticket: ticket)
    guard ticket == generation else { throw TransportError.cancelled }
    guard player.state.playbackStatus == .playing,
          player.queue.currentEntry?.id == current.id,
          let offset = player.queue.entries.enumerated().first(where: { $0.element.id == current.id })?.offset,
          tracks.indices.contains(offset) else { return false }

    var handoff = ApplicationMusicPlayer.Queue.Entries()
    handoff.append(current)
    handoff.append(contentsOf: entries)
    disableRepeat()
    player.transition = .crossfade(options: .init(duration: seconds))
    player.queue.entries = handoff
    // A direct start is still possible if the route can't edit or skip.
    do {
      if player.queue.currentEntry?.id == current.id {
        try await player.skipToNextEntry()
      }
    } catch {
      guard ticket == generation else { throw TransportError.cancelled }
      player.transition = .none
      return false
    }
    guard ticket == generation else { throw TransportError.cancelled }
    guard player.queue.entries.count == handoff.count,
          player.queue.currentEntry?.id == player.queue.entries.dropFirst().first?.id,
          player.state.playbackStatus == .playing else {
      player.transition = .none
      return false
    }
    tracks = [tracks[offset]] + ordered
    index = 1
    lastTime = 0
    lastTick = ProcessInfo.processInfo.systemUptime
    // Limit this preference to the handoff, keeping later cue clocks aligned.
    Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
      guard let self, self.generation == ticket else { return }
      self.player.transition = .none
    }
    return true
  }

  private func play() async throws {
    guard !tracks.isEmpty else { throw TransportError.missing }
    let ticket = generation
    // This is only a request to iOS. It does not enable Focus or block calls.
    if inClass && previousAlerts == nil {
      let audio = AVAudioSession.sharedInstance()
      let previous = audio.prefersNoInterruptionsFromSystemAlerts
      do {
        try audio.setPrefersNoInterruptionsFromSystemAlerts(true)
        previousAlerts = previous
      } catch { /* Some routes don't support this preference. */ }
    }
    try await player.play()
    guard ticket == generation else { throw TransportError.cancelled }
    explicitPause = false
    lastTick = ProcessInfo.processInfo.systemUptime
  }

  private func restoreAlerts() {
    guard let previous = previousAlerts else { return }
    try? AVAudioSession.sharedInstance().setPrefersNoInterruptionsFromSystemAlerts(previous)
    previousAlerts = nil
  }

  private func position() throws -> [String: Any] {
    guard tracks.indices.contains(index) else { throw TransportError.missing }
    let state = player.state.playbackStatus
    let playing = state == .playing || state == .seekingForward || state == .seekingBackward
    let now = ProcessInfo.processInfo.systemUptime
    let time = player.playbackTime
    let current = player.queue.currentEntry
    // The queue entry ID identifies an occurrence, unlike the underlying song ID.
    let offset = current.flatMap { entry in
      player.queue.entries.enumerated().first { $0.element.id == entry.id }?.offset
    }
    if let offset = offset, !tracks.indices.contains(offset) { throw TransportError.changed }
    if playing && current != nil && offset == nil { throw TransportError.changed }

    // A stopped queue can reset to the first item before Flutter resumes.
    // Require evidence of reaching its tail. Never treat a call as an advance.
    let endCandidate = !looping && !explicitPause && lastTick != nil &&
      (state == .stopped || state == .paused)
    if endCandidate {
      let remaining = tracks[index...].reduce(0.0) { $0 + $1.duration } - lastTime
      let elapsed = now - (lastTick ?? now)
      let finalTime = offset == tracks.count - 1 && time >= tracks[tracks.count - 1].duration - 0.15
      let reset = state == .stopped || current == nil || time <= 0.05
      if finalTime || (reset && elapsed + 0.65 >= remaining) {
        index = tracks.count - 1
        lastTime = tracks[index].duration
        lastTick = nil
        restoreAlerts()
        return sample(playing: false, ended: true)
      }
    }
    if let offset = offset, state != .stopped {
      // An interruption can arrive several songs after the last foreground
      // sample. Accept a later entry, but don't seek to zero on a clock reset.
      if offset != index { lastTime = 0 }
      index = offset
      if time.isFinite && time >= 0 && (state != .interrupted || time > 0) {
        lastTime = min(time, tracks[index].duration)
      }
    }
    if playing {
      explicitPause = false
      lastTick = now
    } else {
      lastTick = nil
      restoreAlerts()
    }
    return sample(playing: playing, ended: false)
  }

  private func sample(playing: Bool, ended: Bool) -> [String: Any] {
    ["seconds": lastTime, "occurrence": tracks[index].occurrence,
     "playing": playing, "ended": ended]
  }

  func handle(_ method: String, _ args: [String: Any], reply: @escaping FlutterResult) async {
    do {
      switch method {
      case "browse":
        let page = try await browser.browse(
          query: args["query"] as? String ?? "",
          playlistID: args["playlist"] as? String,
          offset: max(0, args["offset"] as? Int ?? 0))
        reply(page.result)
        return
      case "artwork":
        guard let id = args["librarySongId"] as? String,
              let image = try? await browser.artwork(for: id) else { reply(nil); return }
        reply(FlutterStandardTypedData(bytes: image))
        return
      case "available":
        _ = try await resolver.song(LibraryRecording(args), checking: true)
        reply(true)
        return
      case "loadQueue": try await load(args)
      case "disableRepeat": disableRepeat()
      case "startWorkout":
        reply(try await startWorkout(args))
        return
      case "play": try await play()
      case "pause":
        explicitPause = true
        player.pause()
        restoreAlerts()
      case "seek":
        guard tracks.indices.contains(index),
              let time = (args["seconds"] as? NSNumber)?.doubleValue, time.isFinite
        else { throw TransportError.missing }
        lastTime = min(tracks[index].duration, max(0, time))
        player.playbackTime = lastTime
        if lastTick != nil { lastTick = ProcessInfo.processInfo.systemUptime }
      case "position":
        reply(try position())
        return
      default:
        reply(FlutterMethodNotImplemented)
        return
      }
      reply(nil)
    } catch let failure as LibraryFailure {
      reply(FlutterError(code: failure.reason.rawValue, message: nil, details: failure.details))
    } catch {
      if method == "browse" {
        reply(FlutterError(code: "browse_failed", message: nil, details: nil))
        return
      }
      let code = (error as? TransportError)?.rawValue ?? "prepare_failed"
      let detail = "MusicKit \(method) failed (code \((error as NSError).code))."
      reply(FlutterError(code: code, message: nil, details: ["summary": detail]))
    }
  }
}
