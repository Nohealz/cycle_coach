import AVFoundation
import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let library = RideMusicLibrary()

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    ClassFiles.shared.register(engineBridge.applicationRegistrar.messenger())
    let channel = FlutterMethodChannel(name: "cycle_coach/apple_music",
                                       binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [library] call, reply in
      library.handle(call, reply: reply)
    }
  }
}

// All IDs crossing the channel are opaque strings. A media-library persistent ID
// may exceed the signed integer range. It isn't an Apple Music catalog ID.
private enum LibraryQuery {
  static func item(_ id: String) -> MPMediaItem? {
    guard let value = UInt64(id), value != 0 else { return nil }
    let query = MPMediaQuery.songs()
    query.addFilterPredicate(MPMediaPropertyPredicate(value: NSNumber(value: value),
                                                      forProperty: MPMediaItemPropertyPersistentID))
    return query.items?.first
  }

  static func describe(_ song: MPMediaItem) -> [String: Any]? {
    guard song.mediaType.contains(.music), song.persistentID != 0,
          song.playbackDuration.isFinite, song.playbackDuration > 0 else { return nil }
    return ["id": String(song.persistentID), "title": song.title ?? "Untitled",
            "artist": song.artist ?? "Unknown artist", "album": song.albumTitle ?? "",
            "seconds": song.playbackDuration]
  }

  static func browse(_ args: [String: Any]) -> [String: Any] {
    let search = (args["query"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let listID = args["playlist"] as? String
    let offset = max(0, args["offset"] as? Int ?? 0)
    let fetchLists = listID != nil || (offset == 0 && search.isEmpty)
    let lists = fetchLists ? (MPMediaQuery.playlists().collections as? [MPMediaPlaylist] ?? []) : []
    let items: [MPMediaItem]
    if let id = listID {
      items = lists.first(where: { String($0.persistentID) == id })?.items ?? []
    } else {
      items = MPMediaQuery.songs().items ?? []
    }
    var tracks: [[String: Any]] = []
    var skipped = 0
    for song in items {
      if !search.isEmpty && !(song.title ?? "").localizedCaseInsensitiveContains(search)
          && !(song.artist ?? "").localizedCaseInsensitiveContains(search)
          && !(song.albumTitle ?? "").localizedCaseInsensitiveContains(search) { continue }
      guard let track = describe(song) else { continue }
      if skipped < offset { skipped += 1; continue }
      tracks.append(track)
      if tracks.count == 51 { break }
    }
    let names = lists.map { ["id": String($0.persistentID), "name": $0.name ?? "Untitled"] }
    return ["tracks": Array(tracks.prefix(50)), "playlists": names, "more": tracks.count > 50]
  }
}

// AVPlayer's own gain is independent of the phone and studio speaker volume.
// Only use it with unprotected assets exposed by the authorized music library.
private final class LocalTrack {
  private let audio: AVPlayer
  private let inClass: Bool
  private var restoreAlertPreference: Bool?
  private var observation: NSKeyValueObservation?
  private var prepared: ((Bool) -> Void)?
  private var active = false
  private var seekTarget: TimeInterval?
  private var fadeTimer: Timer?
  private var fadeReply: FlutterResult?

  init(url: URL, inClass: Bool) {
    self.inClass = inClass
    audio = AVPlayer(url: url)
    audio.actionAtItemEnd = .pause
  }

  func prepare(_ completion: @escaping (Bool) -> Void) {
    guard let item = audio.currentItem else { completion(false); return }
    prepared = completion
    observation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      let status = item.status
      if status == .unknown { return }
      DispatchQueue.main.async { self?.finishPrepare(status == .readyToPlay) }
    }
    // Let MediaPlayer handle assets which cannot be opened locally.
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
      self?.finishPrepare(false)
    }
  }

  private func finishPrepare(_ ready: Bool) {
    let completion = prepared
    prepared = nil
    observation = nil
    completion?(ready)
  }

  func play() throws {
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(.playback)
    // A preference for our own AVPlayer session. Calls shown full screen,
    // accepted calls and other apps' audio sessions are outside our control.
    if #available(iOS 14.5, *), inClass, restoreAlertPreference == nil {
      let previous = session.prefersNoInterruptionsFromSystemAlerts
      do {
        try session.setPrefersNoInterruptionsFromSystemAlerts(true)
        restoreAlertPreference = previous
      } catch { /* An unsupported preference must not prevent playback. */ }
    }
    do {
      try session.setActive(true)
    } catch {
      restoreAlerts()
      throw error
    }
    active = true
    audio.volume = 1
    audio.play()
  }

  private func restoreAlerts() {
    if #available(iOS 14.5, *), let value = restoreAlertPreference {
      try? AVAudioSession.sharedInstance().setPrefersNoInterruptionsFromSystemAlerts(value)
      restoreAlertPreference = nil
    }
  }

  func pause() {
    audio.pause()
    restoreAlerts()
    finishFade()
  }

  func stop() {
    pause()
    finishPrepare(false)
    audio.replaceCurrentItem(with: nil)
    if active {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      active = false
    }
  }

  func seek(_ seconds: TimeInterval) {
    seekTarget = seconds
    audio.seek(to: CMTime(seconds: seconds, preferredTimescale: 1000),
               toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
      DispatchQueue.main.async {
        if finished && self?.seekTarget == seconds { self?.seekTarget = nil }
      }
    }
  }

  func position(reply: FlutterResult) {
    guard let item = audio.currentItem, item.status != .failed else {
      reply(FlutterError(code: "prepare_failed", message: nil, details: nil))
      return
    }
    let seconds = seekTarget ?? audio.currentTime().seconds
    let length = item.duration.seconds
    let playing = audio.timeControlStatus != .paused
    let ended = !playing && seekTarget == nil && length.isFinite && length > 0 && seconds >= length - 0.05
    reply(["seconds": seconds.isFinite ? seconds : 0, "playing": playing, "ended": ended])
  }

  func fade(seconds: TimeInterval, reply: @escaping FlutterResult) {
    guard seconds > 0, fadeTimer == nil else { reply(nil); return }
    let start = ProcessInfo.processInfo.systemUptime
    fadeReply = reply
    let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
      guard let track = self else { timer.invalidate(); return }
      let elapsed = ProcessInfo.processInfo.systemUptime - start
      track.audio.volume = Float(max(0, 1 - elapsed / seconds))
      if elapsed >= seconds { track.finishFade() }
    }
    fadeTimer = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  private func finishFade() {
    fadeTimer?.invalidate()
    fadeTimer = nil
    let completion = fadeReply
    fadeReply = nil
    completion?(nil)
  }
}

private final class RideMusicLibrary: NSObject, MPMediaPickerControllerDelegate,
                                       UIAdaptivePresentationControllerDelegate {
  private lazy var player: MPMusicPlayerController = .applicationQueuePlayer
  private var local: LocalTrack?
  private var systemQueue = false
  private var duration: TimeInterval = 0
  private var lastPosition: TimeInterval = 0
  private var started: TimeInterval?
  private var didPlay = false
  private var expectedID: MPMediaEntityPersistentID?
  private var generation = 0
  private weak var activePicker: MPMediaPickerController?
  private var pickerReply: FlutterResult?
  private let queries = DispatchQueue(label: "cycle_coach.library", qos: .userInitiated)

  private static func access(_ status: MPMediaLibraryAuthorizationStatus) -> String {
    switch status {
    case .authorized: return "authorized"
    case .notDetermined: return "undetermined"
    case .denied: return "denied"
    case .restricted: return "restricted"
    @unknown default: return "restricted"
    }
  }

  private func presentPicker(single: Bool, reply: @escaping FlutterResult) {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .first(where: { $0.activationState == .foregroundActive })
    guard pickerReply == nil,
          let presenter = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController,
          presenter.presentedViewController == nil else {
      reply(FlutterError(code: "picker_unavailable", message: nil, details: nil))
      return
    }
    let picker = MPMediaPickerController(mediaTypes: .music)
    picker.delegate = self
    picker.prompt = single ? "Replace track" : "Add to class"
    picker.showsCloudItems = true
    picker.showsItemsWithProtectedAssets = true
    picker.allowsPickingMultipleItems = !single
    picker.modalPresentationStyle = .pageSheet
    picker.presentationController?.delegate = self
    pickerReply = reply
    activePicker = picker
    presenter.present(picker, animated: true)
  }

  private func finishPicker(_ picker: MPMediaPickerController, value: Any?, dismiss: Bool = true) {
    guard picker === activePicker, let reply = pickerReply else { return }
    pickerReply = nil
    activePicker = nil
    if dismiss {
      picker.dismiss(animated: true) { reply(value) }
    } else {
      reply(value)
    }
  }

  func mediaPicker(_ mediaPicker: MPMediaPickerController,
                   didPickMediaItems mediaItemCollection: MPMediaItemCollection) {
    let tracks = mediaItemCollection.items.compactMap(LibraryQuery.describe)
    finishPicker(mediaPicker, value: ["tracks": tracks,
      "skipped": mediaItemCollection.items.count - tracks.count])
  }

  func mediaPickerDidCancel(_ mediaPicker: MPMediaPickerController) {
    finishPicker(mediaPicker, value: nil)
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    if let picker = presentationController.presentedViewController as? MPMediaPickerController {
      finishPicker(picker, value: nil, dismiss: false)
    }
  }

  private var ownsTrack: Bool {
    guard let expected = expectedID else { return false }
    guard let actual = player.nowPlayingItem?.persistentID, actual != 0 else { return !systemQueue }
    return expected == actual
  }

  private func prepareQueue(_ song: MPMediaItem, system: Bool, reply: @escaping FlutterResult) {
    let request = generation
    systemQueue = system
    if system {
      player = MPMusicPlayerController.systemMusicPlayer
    } else {
      player = MPMusicPlayerController.applicationQueuePlayer
    }
    expectedID = song.persistentID
    player.setQueue(with: MPMediaItemCollection(items: [song]))
    // Never change Music's system-wide repeat and shuffle preferences.
    if !system {
      player.repeatMode = .none
      player.shuffleMode = .off
    }
    player.prepareToPlay { error in
      DispatchQueue.main.async {
        guard request == self.generation, error == nil, self.ownsTrack else {
          reply(FlutterError(code: "prepare_failed", message: nil, details: nil))
          return
        }
        self.player.currentPlaybackTime = 0
        reply(nil)
      }
    }
  }

  private func stop() {
    generation += 1
    local?.stop()
    local = nil
    if ownsTrack { player.stop() }
    expectedID = nil
    started = nil
    didPlay = false
    lastPosition = 0
  }

  func handle(_ call: FlutterMethodCall, reply: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let id = args["id"] as? String ?? ""
    func fail(_ code: String) {
      reply(FlutterError(code: code, message: nil, details: nil))
    }
    switch call.method {
    case "awake":
      UIApplication.shared.isIdleTimerDisabled = args["active"] as? Bool ?? false
      reply(nil)
      return
    case "stop":
      stop()
      reply(nil)
      return
    case "settings":
      guard let url = URL(string: UIApplication.openSettingsURLString) else {
        fail("settings_unavailable")
        return
      }
      UIApplication.shared.open(url, options: [:]) { opened in
        if opened { reply(nil) } else { fail("settings_unavailable") }
      }
      return
    default: break
    }

    let access = Self.access(MPMediaLibrary.authorizationStatus())
    if call.method == "status" { reply(access); return }
    if call.method == "authorize" {
      if access == "undetermined" {
        MPMediaLibrary.requestAuthorization { status in
          DispatchQueue.main.async { reply(Self.access(status)) }
        }
      } else {
        reply(access)
      }
      return
    }
    guard access == "authorized" else { fail(access); return }

    switch call.method {
    case "pick":
      presentPicker(single: args["single"] as? Bool == true, reply: reply)
    case "browse":
      queries.async {
        let result = LibraryQuery.browse(args)
        DispatchQueue.main.async { reply(result) }
      }
    case "artwork":
      queries.async {
        let artwork = LibraryQuery.item(id)?.artwork
        DispatchQueue.main.async {
          guard let data = artwork?.image(at: CGSize(width: 96, height: 96))?.jpegData(compressionQuality: 0.8)
          else { reply(nil); return }
          reply(FlutterStandardTypedData(bytes: data))
        }
      }
    case "available":
      queries.async {
        let available = (LibraryQuery.item(id)?.playbackDuration ?? 0) > 0
        DispatchQueue.main.async { reply(available) }
      }
    case "load":
      stop()
      let request = generation
      queries.async {
        let song = LibraryQuery.item(id)
        DispatchQueue.main.async {
          guard request == self.generation else { fail("cancelled"); return }
          guard let song = song, song.playbackDuration > 0 else { fail("missing"); return }
          self.duration = song.playbackDuration
          let system = args["background"] as? Bool == true
          guard !song.hasProtectedAsset, !song.isCloudItem, let url = song.assetURL else {
            self.prepareQueue(song, system: system, reply: reply)
            return
          }
          let track = LocalTrack(url: url, inClass: args["inClass"] as? Bool == true)
          self.local = track
          track.prepare { ready in
            guard request == self.generation else { fail("cancelled"); return }
            if ready {
              reply("local")
            } else {
              self.local?.stop()
              self.local = nil
              self.prepareQueue(song, system: system, reply: reply)
            }
          }
        }
      }
    case "fade":
      guard let track = local else { reply(nil); return }
      let ms = (args["milliseconds"] as? NSNumber)?.doubleValue ?? 0
      track.fade(seconds: min(ms / 1000, 8), reply: reply)
    case "play":
      if let track = local {
        do { try track.play(); reply(nil) } catch { fail("prepare_failed") }
        return
      }
      guard ownsTrack else { fail("changed"); return }
      started = ProcessInfo.processInfo.systemUptime
      player.play()
      reply(nil)
    case "pause":
      started = nil
      if let track = local {
        track.pause()
      } else if ownsTrack {
        player.pause()
      } else {
        fail("changed")
        return
      }
      reply(nil)
    case "seek":
      lastPosition = min(duration, max(0, (args["seconds"] as? NSNumber)?.doubleValue ?? 0))
      if let track = local {
        track.seek(lastPosition)
      } else if ownsTrack {
        player.currentPlaybackTime = lastPosition
      } else {
        fail("changed")
        return
      }
      reply(nil)
    case "position":
      if let track = local { track.position(reply: reply); return }
      if let actual = player.nowPlayingItem?.persistentID, let expected = expectedID,
         actual != 0, actual != expected {
        stop()
        fail("changed")
        return
      }
      let current = player.currentPlaybackTime
      let state = player.playbackState
      if current.isFinite && current > 0 { lastPosition = current }
      let atEnd = didPlay && duration > 0 && lastPosition >= duration - 1.25
      let ended = atEnd && (state == .stopped || (state == .paused && (current <= 0 || current >= duration - 0.15)))
      if state == .playing { didPlay = true; started = nil }
      if let start = started, ProcessInfo.processInfo.systemUptime - start >= 10 {
        stop()
        fail("prepare_failed")
        return
      }
      reply(["seconds": ended ? duration : lastPosition,
             "playing": state == .playing || started != nil, "ended": ended])
    default:
      reply(FlutterMethodNotImplemented)
    }
  }
}
