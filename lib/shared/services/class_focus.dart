import 'dart:async';
import 'package:flutter/services.dart';

/// The user owns the shortcut. A successful callback confirms it finished,
/// never that Focus is enabled or that all notifications will be silenced.
abstract final class ClassFocus {
  static const channel = MethodChannel('cycle_coach/focus');
  static const name = 'Cycle Coach Focus';
  static const extraMinutes = 10;

  static int minutesFor(Duration remaining) =>
      ((remaining.inMilliseconds / Duration.millisecondsPerMinute).ceil() +
              extraMinutes)
          .clamp(1, 1440);

  static Future<bool> start(Duration remaining) => run(minutesFor(remaining));
  static Future<bool> run(int minutes) => _invoke('run', {'minutes': minutes});
  static Future<bool> openShortcuts() => _invoke('openShortcuts', const {});

  static Future<bool> _invoke(String method, Map<String, int> args) async {
    try {
      return await channel
              .invokeMethod<bool>(method, args)
              .timeout(const Duration(seconds: 65)) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    } on TimeoutException {
      return false;
    }
  }
}
