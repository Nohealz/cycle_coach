import MusicKit
import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let library = RideMusicLibrary()

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    ClassFiles.shared.register(engineBridge.applicationRegistrar.messenger())
    ClassFocus.shared.register(engineBridge.applicationRegistrar.messenger())
    let channel = FlutterMethodChannel(name: "cycle_coach/apple_music",
                                       binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [library] call, reply in
      Task { @MainActor in library.handle(call, reply: reply) }
    }
  }
}

// All IDs crossing the channel are opaque strings. A media-library persistent ID
// may exceed the signed integer range. It isn't an Apple Music catalog ID.
enum LibraryQuery {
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

@MainActor
private final class RideMusicLibrary: NSObject, MPMediaPickerControllerDelegate,
                                       UIAdaptivePresentationControllerDelegate {
  private let transport = MusicKitTransport()
  private weak var activePicker: MPMediaPickerController?
  private var pickerReply: FlutterResult?
  private let queries = DispatchQueue(label: "cycle_coach.library", qos: .userInitiated)

  private static func access(_ status: MusicAuthorization.Status) -> String {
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
      transport.stop()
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

    let access = Self.access(MusicAuthorization.currentStatus)
    if call.method == "status" { reply(access); return }
    if call.method == "authorize" {
      if access == "undetermined" {
        Task { @MainActor in
          let status = await MusicAuthorization.request()
          reply(Self.access(status))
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
    case "available", "loadQueue", "startWorkout", "disableRepeat",
         "play", "pause", "seek", "position":
      Task { @MainActor in
        await transport.handle(call.method, args, reply: reply)
      }
    default:
      reply(FlutterMethodNotImplemented)
    }
  }
}
