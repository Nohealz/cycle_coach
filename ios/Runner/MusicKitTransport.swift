import AVFoundation
import Flutter
import Foundation
import MediaPlayer // Metadata for saved library references, never playback.
import MusicKit

/// Resolve only the user's authorized local library. An old MPMediaItem
/// persistent ID is never sent to Apple as a catalog ID.
actor LibraryResolver {
  private var cache: [String: MusicKit.Song] = [:]

  func song(_ id: String) async throws -> MusicKit.Song {
    guard let item = LibraryQuery.item(id), item.playbackDuration > 0 else {
      throw TransportError.missing
    }
    let title = item.title ?? ""
    let artist = item.artist ?? ""
    let album = item.albumTitle ?? ""
    let seconds = item.playbackDuration
    func sameRecording(_ song: MusicKit.Song) -> Bool {
      guard let duration = song.duration, duration.isFinite, abs(duration - seconds) < 1.5 else {
        return false
      }
      return (title.isEmpty || song.title.caseInsensitiveCompare(title) == .orderedSame)
        && (artist.isEmpty || song.artistName.caseInsensitiveCompare(artist) == .orderedSame)
        && (album.isEmpty || (song.albumTitle ?? "").caseInsensitiveCompare(album) == .orderedSame)
    }
    if let cached = cache[id], sameRecording(cached) { return cached }

    // Local MusicKit IDs usually match the decimal persistent ID. Verify
    // metadata too. Never guess between recordings if IDs differ.
    var direct = MusicLibraryRequest<MusicKit.Song>()
    direct.filter(matching: \.id, equalTo: MusicItemID(id))
    let directResponse = try? await direct.response()
    let resolved: MusicKit.Song
    if let exact = directResponse?.items.first(where: { $0.id.rawValue == id && sameRecording($0) }) {
      resolved = exact
    } else {
      guard !title.isEmpty, !artist.isEmpty else { throw TransportError.unplayable }
      var lookup = MusicLibraryRequest<MusicKit.Song>()
      lookup.filter(text: title)
      let candidates = try await lookup.response().items.filter(sameRecording)
      guard candidates.count == 1, let match = candidates.first else {
        throw TransportError.unplayable
      }
      resolved = match
    }
    guard resolved.playParameters != nil else { throw TransportError.unplayable }
    if cache.count >= 256 { cache.removeAll(keepingCapacity: true) }
    cache[id] = resolved
    return resolved
  }
}

enum TransportError: String, Error {
  case missing, unplayable, changed, cancelled
}

/// MusicKit owns the whole contiguous run, including any pre-workout loop.
/// Dart owns the section policy. No timers or Dart callbacks advance a native run.
@MainActor
final class MusicKitTransport {
  private let player = ApplicationMusicPlayer.shared
  private let resolver = LibraryResolver()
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

  func available(_ id: String) async -> Bool {
    (try? await resolver.song(id)) != nil
  }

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
    guard let rows = args["tracks"] as? [[String: String]],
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

  private func resolve(_ rows: [[String: String]], ticket: Int) async throws
    -> ([MusicKit.MusicPlayer.Queue.Entry], [Track]) {
    var entries: [MusicKit.MusicPlayer.Queue.Entry] = []
    var ordered: [Track] = []
    var ids = Set<String>()
    for row in rows {
      guard let id = row["id"], let occurrence = row["occurrence"],
            !occurrence.isEmpty, ids.insert(occurrence).inserted else {
        throw TransportError.missing
      }
      let song = try await resolver.song(id)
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
          let rows = args["tracks"] as? [[String: String]], !rows.isEmpty,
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
      case "available":
        reply(await available(args["id"] as? String ?? ""))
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
    } catch {
      let code = (error as? TransportError)?.rawValue ?? "prepare_failed"
      reply(FlutterError(code: code, message: nil, details: nil))
    }
  }
}
