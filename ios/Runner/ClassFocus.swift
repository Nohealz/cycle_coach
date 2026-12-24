import Flutter
import UIKit

/// Only the user can configure a Focus. Run their named shortcut and wait
/// for the matching response before allowing a class to begin.
@MainActor
final class ClassFocus {
  static let shared = ClassFocus()
  private let scheme = "cyclecoach-focus"
  private var channel: FlutterMethodChannel?
  private var pending: FlutterResult?
  private var token: String?
  private var outcome: Bool?
  private var expiry: Date?

  func register(_ messenger: FlutterBinaryMessenger) {
    let focus = FlutterMethodChannel(name: "cycle_coach/focus", binaryMessenger: messenger)
    channel = focus
    focus.setMethodCallHandler { [weak self] call, reply in
      Task { @MainActor in
        let args = call.arguments as? [String: Any]
        switch call.method {
        case "run":
          guard let minutes = args?["minutes"] as? Int, (1...1440).contains(minutes)
          else { reply(false); return }
          self?.run(minutes: minutes, reply: reply)
        case "openShortcuts":
          guard let url = URL(string: "shortcuts://") else { reply(false); return }
          UIApplication.shared.open(url, options: [:]) { reply($0) }
        default: reply(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func run(minutes: Int, reply: @escaping FlutterResult) {
    guard pending == nil, UIApplication.shared.applicationState == .active else {
      reply(false)
      return
    }
    let request = UUID().uuidString
    let callback = "\(scheme)://reply/\(request)/"
    var url = URLComponents()
    url.scheme = "shortcuts"
    url.host = "x-callback-url"
    url.path = "/run-shortcut"
    url.queryItems = [
      URLQueryItem(name: "name", value: "Cycle Coach Focus"),
      URLQueryItem(name: "input", value: "text"),
      URLQueryItem(name: "text", value: String(minutes)),
      URLQueryItem(name: "x-success", value: callback + "done"),
      URLQueryItem(name: "x-cancel", value: callback + "cancel"),
      URLQueryItem(name: "x-error", value: callback + "error")
    ]
    guard let target = url.url else { reply(false); return }
    token = request
    pending = reply
    expiry = Date().addingTimeInterval(60)
    UIApplication.shared.open(target, options: [:]) { [weak self] opened in
      if !opened { self?.finish(request, success: false) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
      self?.finish(request, success: false)
    }
  }

  func receive(_ contexts: Set<UIOpenURLContext>) {
    guard let request = token else { return }
    for context in contexts {
      let url = context.url
      guard url.scheme == scheme, url.host == "reply", url.pathComponents.count == 3,
            url.pathComponents[1] == request else { continue }
      outcome = url.lastPathComponent == "done"
      if UIApplication.shared.applicationState == .active {
        finish(request, success: outcome == true)
      }
      return
    }
  }

  func becameActive() {
    guard let request = token else { return }
    // iOS may deliver the callback just after the foreground event. A manual
    // return without a callback must never silently start playback.
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
      self?.finish(request, success: self?.outcome == true)
    }
  }

  private func finish(_ request: String, success: Bool) {
    guard request == token, let reply = pending else { return }
    let timely = (expiry?.timeIntervalSinceNow ?? 0) > 0
    pending = nil
    token = nil
    outcome = nil
    expiry = nil
    reply(success && timely && UIApplication.shared.applicationState == .active)
  }
}
