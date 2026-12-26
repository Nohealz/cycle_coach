import MusicKit
import Flutter
import MediaPlayer
import UIKit
import StoreKit
#if canImport(MarketplaceKit)
import enum MarketplaceKit.AppDistributor
#endif

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let library = RideMusicLibrary()

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    UpdateStore().register(engineBridge.applicationRegistrar.messenger())
    ClassFiles.shared.register(engineBridge.applicationRegistrar.messenger())
    ClassFocus.shared.register(engineBridge.applicationRegistrar.messenger())
    let channel = FlutterMethodChannel(name: "cycle_coach/apple_music",
                                       binaryMessenger: engineBridge.applicationRegistrar.messenger())
    channel.setMethodCallHandler { [library] call, reply in
      Task { @MainActor in library.handle(call, reply: reply) }
    }
  }
}

// MediaPlayer remains only for Apple's system picker and legacy artwork.
// Its unsigned persistent IDs cross the channel as opaque strings.
enum SystemPickerItem {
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
    let tracks = mediaItemCollection.items.compactMap(SystemPickerItem.describe)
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
    case "artwork" where args["librarySongId"] == nil:
      queries.async {
        let artwork = SystemPickerItem.item(id)?.artwork
        DispatchQueue.main.async {
          guard let data = artwork?.image(at: CGSize(width: 96, height: 96))?.jpegData(compressionQuality: 0.8)
          else { reply(nil); return }
          reply(FlutterStandardTypedData(bytes: data))
        }
      }
    case "browse", "artwork", "available", "loadQueue", "disableRepeat",
         "play", "pause", "seek", "position":
      Task { @MainActor in
        await transport.handle(call.method, args, reply: reply)
      }
    default:
      reply(FlutterMethodNotImplemented)
    }
  }
}

/// Ask the OS for the distributor directly. A TestFlight install does not
/// need an App Store purchase, a storefront, or an online receipt refresh.
enum UpdateDistribution {
  case testFlight, appStore, unsupported, unverified, unavailable

  #if canImport(MarketplaceKit)
  @available(iOS 17.4, *)
  static func from(_ distributor: AppDistributor) -> Self {
    switch distributor {
    case .testFlight: return .testFlight
    case .appStore: return .appStore
    default: return .unsupported
    }
  }
  #endif

  static func current() async -> Self {
    #if canImport(MarketplaceKit)
    if #available(iOS 17.4, *) {
      let distributor = try? await AppDistributor.current
      if let distributor { return Self.from(distributor) }
    }
    #endif
    return await fromTransaction()
  }

  // iOS 16 through 17.3, or an unavailable distributor service. Never
  // infer a beta from a missing receipt or an unverified transaction.
  private static func fromTransaction() async -> Self {
    do {
      let result = try await StoreKit.AppTransaction.shared
      guard case .verified(let transaction) = result else { return .unverified }
      if transaction.environment == .sandbox { return .testFlight }
      if transaction.environment == .production { return .appStore }
      return .unsupported
    } catch {
      return .unavailable
    }
  }
}

/// Only Apple decides which storefront installed this binary. Remote release
/// notes cannot provide an arbitrary link or change the distribution channel.
@MainActor
private final class UpdateStore {
  private var destination: URL?

  func register(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "cycle_coach/updates", binaryMessenger: messenger)
    channel.setMethodCallHandler { [self] call, reply in
      Task { @MainActor in
        switch call.method {
        case "source":
          reply(await self.source())
        case "open":
          guard let destination = self.destination else { reply(false); return }
          UIApplication.shared.open(destination, options: [:]) { opened in reply(opened) }
        default:
          reply(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func source() async -> [String: String] {
    let version = ProcessInfo.processInfo.operatingSystemVersion
    let os = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    switch await UpdateDistribution.current() {
    case .testFlight:
      destination = URL(string: "itms-beta://")
      return ["channel": "testflight", "os": os]
    case .appStore:
      guard let storefront = await StoreKit.Storefront.current else {
        return ["issue": "storefront"]
      }
      destination = URL(string: "https://apps.apple.com/app/id6755092147")
      return ["channel": "appStore", "os": os, "country": storefront.countryCode]
    case .unsupported: return ["issue": "unsupported"]
    case .unverified: return ["issue": "unverified"]
    case .unavailable: return ["issue": "unavailable"]
    }
  }
}
