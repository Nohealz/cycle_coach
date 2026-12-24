import Flutter
import UIKit
import UniformTypeIdentifiers

final class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
                      options connectionOptions: UIScene.ConnectionOptions) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    ClassFiles.shared.receive(connectionOptions.urlContexts)
  }

  override func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: contexts)
    ClassFocus.shared.receive(contexts)
    ClassFiles.shared.receive(contexts)
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    ClassFocus.shared.becameActive()
  }
}

/// iOS imports a copy into the app's inbox. Queue URLs only until Flutter
/// has a navigator and the instructor has ended any active session.
final class ClassFiles: NSObject, UIDocumentPickerDelegate {
  static let shared = ClassFiles()
  private static let typeID = "com.electrotraide.cycle-coach.plan"
  private static let limit = 8 * 1024 * 1024
  private var channel: FlutterMethodChannel?
  private var pending: [URL] = []
  private var result: FlutterResult?
  private var temporaryDirectory: URL?

  func register(_ messenger: FlutterBinaryMessenger) {
    let files = FlutterMethodChannel(name: "cycle_coach/files", binaryMessenger: messenger)
    channel = files
    files.setMethodCallHandler { [weak self] call, reply in
      self?.handle(call, reply: reply)
    }
  }

  func receive(_ contexts: Set<UIOpenURLContext>) {
    for context in contexts {
      let url = context.url
      guard url.isFileURL, url.pathExtension.lowercased() == "cyclecoach",
            !pending.contains(url) else { continue }
      pending.append(url)
    }
    if !pending.isEmpty { channel?.invokeMethod("filesAvailable", arguments: nil) }
  }

  private func handle(_ call: FlutterMethodCall, reply: @escaping FlutterResult) {
    guard result == nil else { reply(failure("busy")); return }
    if call.method == "takePending" {
      guard !pending.isEmpty else { reply(nil); return }
      result = reply
      read(pending.removeFirst())
      return
    }

    guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
      .first(where: { $0.activationState == .foregroundActive }),
      var presenter = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
    else { reply(failure("no_window")); return }
    while let top = presenter.presentedViewController { presenter = top }
    guard !presenter.isBeingDismissed else { reply(failure("busy")); return }
    result = reply
    switch call.method {
    case "pick":
      let picker: UIDocumentPickerViewController
      if #available(iOS 14.0, *) {
        let type = UTType(exportedAs: Self.typeID, conformingTo: .data)
        picker = UIDocumentPickerViewController(forOpeningContentTypes: [type], asCopy: true)
      } else {
        picker = UIDocumentPickerViewController(documentTypes: [Self.typeID], in: .import)
      }
      picker.delegate = self
      presenter.present(picker, animated: true)
    case "save", "share":
      guard let args = call.arguments as? [String: Any],
            let name = args["name"] as? String, let data = args["data"] as? String,
            data.utf8.count <= Self.limit else { finish(failure("invalid")); return }
      do {
        let directory = FileManager.default.temporaryDirectory
          .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        temporaryDirectory = directory
        let clean = name.replacingOccurrences(of: "[^\\p{L}\\p{N} _-]", with: "",
                                               options: .regularExpression)
        let base = String(clean.prefix(48)).trimmingCharacters(in: .whitespaces)
        let url = directory.appendingPathComponent(base.isEmpty ? "Cycle Coach" : base)
          .appendingPathExtension("cyclecoach")
        try Data(data.utf8).write(to: url, options: .atomic)
        if call.method == "share" {
          let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
          sheet.completionWithItemsHandler = { [weak self] _, completed, _, error in
            guard let self = self else { return }
            if error != nil { self.finish(self.failure("share_failed")) }
            else { self.finish(completed) }
          }
          if let popover = sheet.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY,
                                        width: 1, height: 1)
            popover.permittedArrowDirections = []
          }
          presenter.present(sheet, animated: true)
        } else {
          let picker: UIDocumentPickerViewController
          if #available(iOS 14.0, *) {
            picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
          } else {
            picker = UIDocumentPickerViewController(url: url, in: .exportToService)
          }
          picker.delegate = self
          presenter.present(picker, animated: true)
        }
      } catch {
        finish(failure("write_failed"))
      }
    default:
      finish(FlutterMethodNotImplemented)
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(nil)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else { finish(nil); return }
    if temporaryDirectory != nil { finish(true) } else { read(url) }
  }

  private func read(_ url: URL) {
    DispatchQueue.global(qos: .userInitiated).async {
      let access = url.startAccessingSecurityScopedResource()
      defer { if access { url.stopAccessingSecurityScopedResource() } }
      do {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey])
        guard url.isFileURL, url.pathExtension.lowercased() == "cyclecoach",
              values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size > 0, size <= Self.limit
        else { throw CocoaError(.fileReadCorruptFile) }
        let handle = try FileHandle(forReadingFrom: url)
        defer { handle.closeFile() }
        let bytes = handle.readData(ofLength: Self.limit + 1)
        guard bytes.count == size, let data = String(data: bytes, encoding: .utf8)
        else { throw CocoaError(.fileReadCorruptFile) }
        // Remove only Apple's temporary import copy in our own Inbox.
        let inbox = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
          .first?.appendingPathComponent("Inbox", isDirectory: true)
        if let inbox = inbox, url.deletingLastPathComponent().resolvingSymlinksInPath().path ==
          inbox.resolvingSymlinksInPath().path {
          try? FileManager.default.removeItem(at: url)
        }
        DispatchQueue.main.async { self.finish(data) }
      } catch {
        DispatchQueue.main.async { self.finish(self.failure("invalid")) }
      }
    }
  }

  private func failure(_ code: String) -> FlutterError {
    FlutterError(code: code, message: "Could not open or save the class file.", details: nil)
  }

  private func finish(_ value: Any?) {
    if let directory = temporaryDirectory { try? FileManager.default.removeItem(at: directory) }
    temporaryDirectory = nil
    let reply = result
    result = nil
    reply?(value)
  }
}
