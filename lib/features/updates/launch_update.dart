import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

/// Production overrides this with the *one future* created in bootstrap.
/// Rebuilding widgets, navigation and app lifecycle events cannot start a request.
final launchUpdateProvider = FutureProvider<LaunchUpdate?>(
  (_) => null,
  retry: (_, _) => null,
);

enum UpdateLevel { optional, recommended, required }

class LaunchUpdate {
  const LaunchUpdate({
    required this.level,
    required this.version,
    required this.testFlight,
    required this.notes,
    this.build,
    this.preview = false,
  });

  final UpdateLevel level;
  final String version, notes;
  final bool testFlight, preview;
  final int? build;
  String get destination => testFlight ? 'TestFlight' : 'App Store';
  String get label => build == null ? version : '$version ($build)';

  Future<bool> open() async {
    if (preview) return false;
    try {
      return await _channel.invokeMethod<bool>('open') == true;
    } catch (_) {
      return false;
    }
  }

  static const _channel = MethodChannel('cycle_coach/updates');
  static final _feed = Uri.https(
    'raw.githubusercontent.com',
    '/Nohealz/cycle_coach/main/updates/ios.json',
  );

  static Future<LaunchUpdate?> check({
    required http.Client client,
    Duration timeout = const Duration(milliseconds: 2500),
  }) async {
    try {
      // Start together. Even a late reply from StoreKit cannot initiate a
      // second request or produce a prompt after the startup deadline.
      final (source, package, response) = await (
        _channel.invokeMapMethod<String, String>('source'),
        PackageInfo.fromPlatform(),
        client.get(_feed),
      ).wait.timeout(timeout);
      if (source == null ||
          response.statusCode != 200 ||
          response.bodyBytes.length > 16384) {
        return null;
      }
      final policy = jsonDecode(utf8.decode(response.bodyBytes));
      if (policy is! Map ||
          policy['bundle'] != package.packageName ||
          policy['schema'] != 1) {
        return null;
      }
      final channel = source['channel'];
      if (channel != 'testflight' && channel != 'appStore') return null;
      final release = policy[channel];
      if (release is! Map) return null;
      return evaluate(
        release,
        testFlight: channel == 'testflight',
        installed: package.version,
        installedBuild: package.buildNumber,
        os: source['os'] ?? '',
        now: DateTime.now().toUtc(),
      );
    } catch (_) {
      // A failed launch check must never lock an instructor out of a class.
      return null;
    } finally {
      client.close();
    }
  }

  static LaunchUpdate? evaluate(
    Map release, {
    required bool testFlight,
    required String installed,
    required String installedBuild,
    required String os,
    required DateTime now,
  }) {
    final latest = release['latest'];
    final notes = release['notes'] ?? '';
    final minimum = release['minimum'];
    final build = release['build'];
    final minimumBuild = release['minimumBuild'];
    final prompt = release['prompt'] ?? 'recommended';
    final expires = release['expiresAt'];
    final minOS = release['minOS'];
    final currentBuild = int.tryParse(installedBuild);
    if (!_validVersion(latest) ||
        !_validVersion(installed) ||
        notes is! String ||
        notes.length > 1500 ||
        (prompt != 'optional' && prompt != 'recommended') ||
        (minimum != null &&
            (!_validVersion(minimum) || _compare(minimum, latest) > 0)) ||
        (testFlight && (build is! int || build < 1 || currentBuild == null)) ||
        (minimumBuild != null &&
            (!testFlight ||
                minimum == null ||
                minimumBuild is! int ||
                minimumBuild < 1 ||
                (_compare(minimum, latest) == 0 && minimumBuild > build))) ||
        (minOS != null &&
            (!_validVersion(minOS) ||
                !_validVersion(os) ||
                _compare(os, minOS) < 0))) {
      return null;
    }
    if (expires != null) {
      if (expires is! String) return null;
      final end = DateTime.tryParse(expires);
      if (end == null || !end.isUtc || !end.isAfter(now)) return null;
    }
    bool behind(String version, int? targetBuild) {
      final order = _compare(installed, version);
      return order < 0 ||
          (order == 0 &&
              testFlight &&
              targetBuild != null &&
              currentBuild! < targetBuild);
    }

    if (!behind(latest, testFlight ? build : null)) return null;
    return LaunchUpdate(
      level: minimum != null && behind(minimum, minimumBuild)
          ? UpdateLevel.required
          : prompt == 'optional'
          ? UpdateLevel.optional
          : UpdateLevel.recommended,
      version: latest,
      testFlight: testFlight,
      build: testFlight ? build : null,
      notes: notes.trim(),
    );
  }

  static bool _validVersion(Object? value) =>
      value is String && RegExp(r'^\d{1,9}(\.\d{1,9}){0,2}$').hasMatch(value);

  static int _compare(String left, String right) {
    final a = left.split('.');
    final b = right.split('.');
    for (var i = 0; i < 3; i++) {
      final delta =
          (i < a.length ? int.parse(a[i]) : 0) -
          (i < b.length ? int.parse(b[i]) : 0);
      if (delta != 0) return delta;
    }
    return 0;
  }
}
