import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let library = RideMusicLibrary()

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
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

private final class RideMusicLibrary: NSObject, MPMediaPickerControllerDelegate,
                                       UIAdaptivePresentationControllerDelegate {
  private lazy var player = MPMusicPlayerController.applicationQueuePlayer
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

  private func stop() {
    generation += 1
    player.stop()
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
          self.expectedID = song.persistentID
          self.duration = song.playbackDuration
          self.player.setQueue(with: MPMediaItemCollection(items: [song]))
          self.player.repeatMode = .none
          self.player.shuffleMode = .off
          self.player.prepareToPlay { error in
            DispatchQueue.main.async {
              guard request == self.generation else { fail("cancelled"); return }
              guard error == nil else { fail("prepare_failed"); return }
              self.player.currentPlaybackTime = 0
              reply(nil)
            }
          }
        }
      }
    case "play":
      guard expectedID != nil else { fail("missing"); return }
      started = ProcessInfo.processInfo.systemUptime
      player.play()
      reply(nil)
    case "pause":
      started = nil
      player.pause()
      reply(nil)
    case "seek":
      lastPosition = min(duration, max(0, (args["seconds"] as? NSNumber)?.doubleValue ?? 0))
      player.currentPlaybackTime = lastPosition
      reply(nil)
    case "position":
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
