import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'storefront.dart';

final updateChecksEnabled = Provider<bool>((_) => false);

final launchUpdateProvider = FutureProvider<LaunchUpdate?>((ref) {
  if (!ref.watch(updateChecksEnabled)) return null;
  return LaunchUpdate.check(client: http.Client());
}, retry: (_, _) => null);

/// A successful check returns null only when no compatible upgrade is available.
/// A failed check is distinct so a transient outage cannot dismiss a known gate.
class LaunchUpdate {
  const LaunchUpdate({
    required this.version,
    required this.testFlight,
    this.build,
    this.preview = false,
    this.validUntil,
  });

  final String version;
  final bool testFlight, preview;
  final int? build;
  final DateTime? validUntil;
  bool get expired =>
      validUntil != null && !validUntil!.isAfter(DateTime.now().toUtc());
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
  static const _bundle = 'com.electrotraide.cycle-coach';
  static const _appId = 6755092147;
  static final _beta = Uri.https(
    'raw.githubusercontent.com',
    '/Nohealz/cycle_coach/ios-updates/updates/ios.json',
  );
  static const _cacheKey = 'cycle_coach_required_update';

  static Future<LaunchUpdate?> check({
    required http.Client client,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final timer = Stopwatch()..start();
    try {
      final (source, package, prefs) = await (
        _channel.invokeMapMethod<String, String>('source'),
        PackageInfo.fromPlatform(),
        SharedPreferences.getInstance(),
      ).wait.timeout(timeout);
      final beta = source?['channel'] == 'testflight';
      final country = lookupCountry(source?['country']);
      if (package.packageName != _bundle ||
          !_validVersion(package.version) ||
          !_validVersion(source?['os']) ||
          (!beta && (source?['channel'] != 'appStore' || country == null))) {
        throw const FormatException('Unknown installation or storefront');
      }
      final os = source!['os']!;
      final key = [
        source['channel'],
        country,
        package.version,
        package.buildNumber,
        os,
      ].join('/');
      final url = beta
          ? _beta
          : Uri.https('itunes.apple.com', '/lookup', {
              'id': '$_appId',
              'country': country!,
            });
      LaunchUpdate? result;
      try {
        final response = await client
            .get(url, headers: const {'Cache-Control': 'no-cache'})
            .timeout(timeout - timer.elapsed);
        final release = _parse(response, beta);
        result = release == null
            ? null
            : evaluate(
                release,
                testFlight: beta,
                installed: package.version,
                installedBuild: package.buildNumber,
                os: os,
              );
      } catch (_) {
        // A failed refresh cannot revoke a recent, verified requirement.
        final cached = prefs.getString(_cacheKey);
        if (cached != null) {
          final data = jsonDecode(cached) as Map;
          if (data['key'] == key &&
              _timestamp(data['until']).isAfter(DateTime.now().toUtc())) {
            return evaluate(
              data,
              testFlight: beta,
              installed: package.version,
              installedBuild: package.buildNumber,
              os: os,
            );
          }
        }
        rethrow;
      }
      // Bound even a slow preference write so startup always has a deadline.
      try {
        if (result != null) {
          await prefs
              .setString(
                _cacheKey,
                jsonEncode({
                  'key': key,
                  'until': result.validUntil!.toIso8601String(),
                  'latest': result.version,
                  'build': result.build,
                  'minOS': os,
                }),
              )
              .timeout(timeout - timer.elapsed);
        } else if (prefs.containsKey(_cacheKey)) {
          await prefs.remove(_cacheKey).timeout(timeout - timer.elapsed);
        }
      } catch (_) {
        // A storage failure must not override a successful store response.
      }
      return result;
    } finally {
      client.close();
    }
  }

  static Map? _parse(http.Response response, bool beta) {
    if (response.statusCode != 200 ||
        response.bodyBytes.length > (beta ? 16384 : 262144)) {
      throw const FormatException('Update lookup unavailable');
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
    final now = DateTime.now().toUtc();
    if (beta) {
      if (data['schema'] != 2 ||
          data['bundle'] != _bundle ||
          !data.containsKey('testflight')) {
        throw const FormatException('Invalid TestFlight feed');
      }
      final validUntil = _timestamp(data['validUntil']);
      if (!validUntil.isAfter(now) ||
          validUntil.isAfter(now.add(const Duration(hours: 25)))) {
        throw const FormatException('Stale TestFlight feed');
      }
      final release = data['testflight'] as Map?;
      if (release == null) return null;
      final expires = _timestamp(release['expiresAt']);
      if (!expires.isAfter(now)) return null;
      return {
        ...release,
        'until': (expires.isBefore(validUntil) ? expires : validUntil)
            .toIso8601String(),
      };
    }
    final results = data['results'] as List;
    if (results.isEmpty && data['resultCount'] == 0) return null;
    final row = results.single as Map;
    if (data['resultCount'] != 1 ||
        row['trackId'] != _appId ||
        row['bundleId'] != _bundle) {
      throw const FormatException('Wrong App Store listing');
    }
    return {
      'latest': row['version'],
      'minOS': row['minimumOsVersion'],
      'until': now.add(const Duration(hours: 24)).toIso8601String(),
    };
  }

  static DateTime _timestamp(Object? value) {
    final date = value is String ? DateTime.tryParse(value) : null;
    if (date == null || !date.isUtc) {
      throw const FormatException('Invalid expiry');
    }
    return date;
  }

  static LaunchUpdate? evaluate(
    Map release, {
    required bool testFlight,
    required String installed,
    required String installedBuild,
    required String os,
  }) {
    final latest = release['latest'];
    final build = release['build'];
    final minOS = release['minOS'];
    final current = int.tryParse(installedBuild);
    if (!_validVersion(latest) ||
        !_validVersion(installed) ||
        !_validVersion(minOS) ||
        !_validVersion(os) ||
        (testFlight && (build is! int || build < 1 || current == null))) {
      throw const FormatException('Invalid version');
    }
    if (_compare(os, minOS) < 0) return null;
    final order = _compare(installed, latest);
    if (order > 0 || (order == 0 && (!testFlight || current! >= build))) {
      return null;
    }
    return LaunchUpdate(
      version: latest,
      testFlight: testFlight,
      build: testFlight ? build : null,
      validUntil: release['until'] == null
          ? null
          : _timestamp(release['until']),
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
