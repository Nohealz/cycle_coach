import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'storefront.dart';

final updateChecksEnabled = Provider<bool>((_) => false);

final launchUpdateProvider = FutureProvider<UpdateCheckResult?>((ref) {
  if (!ref.watch(updateChecksEnabled)) return null;
  return LaunchUpdate.check(client: http.Client());
}, retry: (_, _) => null);

/// Only safe, known messages reach Settings. Do not show raw platform errors,
/// response bodies, or store account information.
class UpdateCheckFailure implements Exception {
  const UpdateCheckFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Keep the verified listing visible in Settings even when the installed
/// build is current. Only a compatible, newer listing can gate the app.
class UpdateCheckResult {
  const UpdateCheckResult({
    required this.testFlight,
    this.listedVersion,
    this.installedAhead = false,
    this.requiredUpdate,
  });

  final bool testFlight;
  final String? listedVersion;
  final bool installedAhead;
  final LaunchUpdate? requiredUpdate;

  String get summary {
    final store = testFlight ? 'TestFlight' : 'App Store';
    if (requiredUpdate != null) {
      return '$store update required after this class.';
    }
    if (testFlight) {
      if (installedAhead) {
        return 'Your installed build is newer than the last TestFlight sync. '
            'Check again in a few minutes.';
      }
      if (listedVersion == null) {
        return 'The last TestFlight sync found no available build.';
      }
      return 'Last TestFlight sync showed $listedVersion. No newer compatible version found.';
    }
    if (listedVersion == null) return '$store checked. No release available.';
    return '$store lists $listedVersion. No newer compatible version found.';
  }
}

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

  static Future<UpdateCheckResult> check({
    required http.Client client,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final timer = Stopwatch()..start();
    Duration remaining() => timeout - timer.elapsed;
    var step = 'identifying the installation source';
    try {
      // Keep the single startup deadline, but retain which operation failed.
      final source = await _channel
          .invokeMapMethod<String, String>('source')
          .timeout(remaining());
      final channel = source?['channel'];
      final beta = channel == 'testflight';
      if (source == null || (!beta && channel != 'appStore')) {
        throw UpdateCheckFailure(switch (source?['issue']) {
          'storefront' => 'Apple could not report the App Store country.',
          'unsupported' => 'iOS did not identify TestFlight or the App Store.',
          'unverified' => 'StoreKit could not verify this installation.',
          'unavailable' => 'iOS could not retrieve the installation record.',
          _ => 'iOS did not report how Cycle Coach was installed.',
        });
      }
      final country = lookupCountry(source['country']);
      if (!beta && country == null) {
        throw const UpdateCheckFailure('Unknown App Store country.');
      }
      final os = source['os'];
      if (os == null || !_validVersion(os)) {
        throw const UpdateCheckFailure('Could not read the iOS version.');
      }
      step = 'reading the installed app version';
      final package = await PackageInfo.fromPlatform().timeout(remaining());
      if (package.packageName != _bundle) {
        throw const UpdateCheckFailure(
          'The installed app ID does not match Cycle Coach.',
        );
      }
      if (!_validVersion(package.version) ||
          (beta && int.tryParse(package.buildNumber) == null)) {
        throw const UpdateCheckFailure(
          'Invalid installed version or build number.',
        );
      }
      step = 'reading saved update information';
      final prefs = await SharedPreferences.getInstance().timeout(remaining());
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
      final service = beta ? 'TestFlight update feed' : 'App Store';
      step = 'contacting the $service';
      final UpdateCheckResult report;
      try {
        final response = await client
            .get(url, headers: const {'Cache-Control': 'no-cache'})
            .timeout(remaining());
        if (response.statusCode != 200) {
          throw UpdateCheckFailure(
            'The $service returned HTTP ${response.statusCode}.',
          );
        }
        step = 'validating the $service response';
        final release = _parse(response, beta);
        if (release == null) {
          report = UpdateCheckResult(testFlight: beta);
        } else {
          report = evaluate(
            release,
            testFlight: beta,
            installed: package.version,
            installedBuild: package.buildNumber,
            os: os,
          );
        }
      } catch (_) {
        // A failed refresh cannot revoke a recent, verified requirement.
        try {
          final cached = prefs.getString(_cacheKey);
          if (cached != null) {
            final data = jsonDecode(cached) as Map;
            if (data['key'] == key &&
                _timestamp(data['until']).isAfter(DateTime.now().toUtc())) {
              final cachedReport = evaluate(
                data,
                testFlight: beta,
                installed: package.version,
                installedBuild: package.buildNumber,
                os: os,
              );
              if (cachedReport.requiredUpdate != null) return cachedReport;
            }
          }
        } catch (_) {
          // A damaged cache must not hide the original lookup failure.
        }
        rethrow;
      }
      // Bound even a slow preference write so startup always has a deadline.
      try {
        final result = report.requiredUpdate;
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
              .timeout(remaining());
        } else if (prefs.containsKey(_cacheKey)) {
          await prefs.remove(_cacheKey).timeout(remaining());
        }
      } catch (_) {
        // A storage failure must not override a successful store response.
      }
      return report;
    } on UpdateCheckFailure {
      rethrow;
    } on TimeoutException {
      throw UpdateCheckFailure('Timed out while $step.');
    } on http.ClientException {
      throw UpdateCheckFailure('Network error while $step.');
    } on MissingPluginException {
      throw UpdateCheckFailure('Missing iOS service while $step.');
    } catch (_) {
      throw UpdateCheckFailure('Error while $step.');
    } finally {
      client.close();
    }
  }

  static Map? _parse(http.Response response, bool beta) {
    if (response.bodyBytes.length > (beta ? 16384 : 262144)) {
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
        throw const UpdateCheckFailure(
          'The TestFlight feed has expired or the iPhone clock is incorrect.',
        );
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

  static UpdateCheckResult evaluate(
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
    // Compare once for both the update gate and the Settings message.
    // An install from TestFlight can precede the next published feed.
    final order = _compare(installed, latest);
    final installedOrder = order == 0 && testFlight
        ? current!.compareTo(build as int)
        : order;
    final listing = LaunchUpdate(
      version: latest,
      testFlight: testFlight,
      build: testFlight ? build : null,
      validUntil: release['until'] == null
          ? null
          : _timestamp(release['until']),
    );
    return UpdateCheckResult(
      testFlight: testFlight,
      listedVersion: listing.label,
      installedAhead: installedOrder > 0,
      requiredUpdate: installedOrder < 0 && _compare(os, minOS) >= 0
          ? listing
          : null,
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
