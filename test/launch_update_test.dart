import 'dart:async';
import 'dart:convert';
import 'package:cycle_coach/app.dart';
import 'package:cycle_coach/features/backup/activity.dart';
import 'package:cycle_coach/features/updates/launch_update.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'fixtures.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'widget_helpers.dart';

const _channel = MethodChannel('cycle_coach/updates');
const _bundle = 'com.electrotraide.cycle-coach';
const _required = LaunchUpdate(version: '0.4.10', build: 42, testFlight: true);
String stamp(int hours) =>
    DateTime.now().toUtc().add(Duration(hours: hours)).toIso8601String();
Map get beta => {
  'latest': '0.4.10',
  'build': 42,
  'minOS': '16.0',
  'expiresAt': stamp(50),
};
Map get feed => {
  'schema': 2,
  'bundle': _bundle,
  'validUntil': stamp(12),
  'testflight': beta,
};

LaunchUpdate? decide(
  Map changes, {
  String installed = '0.4.9',
  String build = '40',
  bool testFlight = true,
}) => LaunchUpdate.evaluate(
  {...beta, ...changes},
  testFlight: testFlight,
  installed: installed,
  installedBuild: build,
  os: '17.5',
).requiredUpdate;

void main() {
  useTestFonts();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late String store;
  late List<String> calls;
  setUp(() {
    calls = [];
    store = 'testflight';
    SharedPreferences.setMockInitialValues({
      PreferenceStore.key: acceptedSettings(),
    });
    PackageInfo.setMockInitialValues(
      appName: 'Cycle Coach',
      packageName: _bundle,
      version: '0.4.9',
      buildNumber: '40',
      buildSignature: '',
    );
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      if (call.method == 'source') {
        return {'channel': store, 'os': '17.5', 'country': 'GBR'};
      }
      if (call.method == 'open') return false;
      fail('Unexpected action');
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  Future<LaunchUpdate?> check(
    Object data, {
    int status = 200,
  }) => LaunchUpdate.check(
    client: MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.headers['Cache-Control'], 'no-cache');
      if (store == 'testflight') {
        expect(
          request.url.toString(),
          'https://raw.githubusercontent.com/Nohealz/cycle_coach/ios-updates/updates/ios.json',
        );
      } else {
        expect(request.url.host, 'itunes.apple.com');
        expect(request.url.path, '/lookup');
        expect(request.url.queryParameters, {
          'id': '6755092147',
          'country': 'GB',
        });
      }
      return http.Response(jsonEncode(data), status);
    }),
  ).then((result) => result.requiredUpdate);

  Matcher failsWith(String text) => throwsA(
    isA<UpdateCheckFailure>().having(
      (e) => e.message,
      'detail',
      contains(text),
    ),
  );

  test(
    'a direct TestFlight result needs no receipt or App Store country',
    () async {
      messenger.setMockMethodCallHandler(
        _channel,
        (_) async => {'channel': 'testflight', 'os': '26.2.0'},
      );
      final result = await check(feed);
      expect(result?.label, '0.4.10 (42)');
      expect(result?.destination, 'TestFlight');
    },
  );

  test(
    'a failed installation lookup is distinct from an unreachable feed',
    () async {
      for (final (issue, detail) in [
        ('unavailable', 'installation record'),
        ('unverified', 'StoreKit'),
        ('storefront', 'App Store country'),
        ('unsupported', 'did not identify'),
      ]) {
        messenger.setMockMethodCallHandler(
          _channel,
          (_) async => {'issue': issue},
        );
        var contactedServer = false;
        await expectLater(
          LaunchUpdate.check(
            client: MockClient((_) async {
              contactedServer = true;
              return http.Response('', 500);
            }),
          ),
          failsWith(detail),
        );
        expect(contactedServer, isFalse);
      }
      messenger.setMockMethodCallHandler(_channel, (_) async => null);
      await expectLater(
        check(feed),
        failsWith('how Cycle Coach was installed'),
      );
    },
  );

  test(
    'distinguish network, status, freshness, and invalid feed errors',
    () async {
      await expectLater(
        LaunchUpdate.check(
          client: MockClient(
            (_) async => throw http.ClientException('private details'),
          ),
        ),
        failsWith('Network error while contacting the TestFlight update feed'),
      );
      await expectLater(check({}, status: 503), failsWith('HTTP 503'));
      await expectLater(
        check({...feed, 'validUntil': stamp(-1)}),
        failsWith('expired'),
      );
      await expectLater(
        check({'schema': 9}),
        failsWith('validating the TestFlight'),
      );
    },
  );

  test(
    'a current beta reports the checked version and build without a gate',
    () async {
      final report = await LaunchUpdate.check(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              ...feed,
              'testflight': {...beta, 'latest': '0.4.9', 'build': 40},
            }),
            200,
          ),
        ),
      );
      expect(report.requiredUpdate, isNull);
      expect(
        report.summary,
        contains('Last TestFlight sync showed 0.4.9 (40)'),
      );
    },
  );

  test(
    'a direct install can lead the TestFlight feed until the next sync',
    () async {
      PackageInfo.setMockInitialValues(
        appName: 'Cycle Coach',
        packageName: _bundle,
        version: '0.4.9',
        buildNumber: '23',
        buildSignature: '',
      );
      Future<UpdateCheckResult> sync(String latest, int build) =>
          LaunchUpdate.check(
            client: MockClient(
              (_) async => http.Response(
                jsonEncode({
                  ...feed,
                  'testflight': {...beta, 'latest': latest, 'build': build},
                }),
                200,
              ),
            ),
          );
      for (final (version, build) in [
        ('0.4.8', 22),
        ('0.4.8', 99),
        ('0.4.9', 22),
      ]) {
        final report = await sync(version, build);
        expect(report.requiredUpdate, isNull);
        expect(report.summary, contains('newer than the last TestFlight sync'));
        expect(report.summary, isNot(contains('$version ($build)')));
      }
      final current = await sync('0.4.9', 23);
      expect(
        current.summary,
        contains('Last TestFlight sync showed 0.4.9 (23)'),
      );
      expect(current.requiredUpdate, isNull);
      expect((await sync('0.4.9', 24)).requiredUpdate?.label, '0.4.9 (24)');
      expect((await sync('0.4.10', 1)).requiredUpdate?.label, '0.4.10 (1)');
    },
  );

  test('every newer compatible version or TestFlight rebuild is mandatory', () {
    expect(decide({})?.label, '0.4.10 (42)');
    expect(decide({}, installed: '0.4.10')?.build, 42);
    expect(decide({}, installed: '0.4.10', build: '42'), isNull);
    expect(decide({}, installed: '0.4.10', build: '45'), isNull);
    expect(decide({}, installed: '0.5.0'), isNull);
    expect(decide({'minOS': '18.0'}), isNull);
    expect(
      decide({'latest': '1.0'}, installed: '1.0.0', testFlight: false),
      isNull,
    );
    for (final invalid in [
      {'latest': 'garbage'},
      {'build': 0},
      {'minOS': null},
    ]) {
      expect(() => decide(invalid), throwsFormatException);
    }
  });
  test(
    'TestFlight requires verified metadata, freshness and an unexpired build',
    () async {
      for (final invalid in [
        {...feed, 'schema': 1},
        {...feed, 'bundle': 'wrong'},
        {...feed, 'validUntil': stamp(-2)},
        {
          ...feed,
          'testflight': {...beta, 'expiresAt': 'bad'},
        },
      ]) {
        await expectLater(check(invalid), throwsA(isA<UpdateCheckFailure>()));
      }
      expect(
        await check({
          ...feed,
          'testflight': {...beta, 'expiresAt': stamp(-1)},
        }),
        isNull,
      );
      expect(await check({...feed, 'testflight': null}), isNull);
      expect((await check(feed))?.destination, 'TestFlight');
    },
  );
  test(
    'a failed lookup cannot clear a known requirement, a withdrawal can',
    () async {
      expect((await check(feed))?.build, 42);
      expect((await check({}, status: 503))?.build, 42);
      expect(await check({...feed, 'testflight': null}), isNull);
      await expectLater(
        check({}, status: 503),
        throwsA(isA<UpdateCheckFailure>()),
      );
    },
  );
  test(
    'old cached requirements expire and do not cross release channels',
    () async {
      await check(feed);
      store = 'appStore';
      await expectLater(
        check({}, status: 503),
        throwsA(isA<UpdateCheckFailure>()),
      );
      store = 'testflight';
      final prefs = await SharedPreferences.getInstance();
      const key = 'cycle_coach_required_update';
      final old = jsonDecode(prefs.getString(key)!) as Map;
      await prefs.setString(key, jsonEncode({...old, 'until': stamp(-1)}));
      await expectLater(
        check({}, status: 503),
        throwsA(isA<UpdateCheckFailure>()),
      );
    },
  );
  test(
    'use the current App Store country and verify app ID, bundle and minimum OS',
    () async {
      store = 'appStore';
      Map listing(Map fields) => {
        'resultCount': 1,
        'results': [
          {
            'trackId': 6755092147,
            'bundleId': _bundle,
            'minimumOsVersion': '16.0',
            'version': '1.0',
            ...fields,
          },
        ],
      };
      await expectLater(
        check(listing({'trackId': 1})),
        throwsA(isA<UpdateCheckFailure>()),
      );
      await expectLater(
        check(listing({'bundleId': 'other'})),
        throwsA(isA<UpdateCheckFailure>()),
      );
      expect(await check(listing({'minimumOsVersion': '19.0'})), isNull);
      expect(await check({'resultCount': 0, 'results': []}), isNull);
      final update = await check(listing({}));
      expect(update?.destination, 'App Store');
      expect(update?.label, '1.0');
      store = 'unknown';
      await expectLater(check(feed), throwsA(isA<UpdateCheckFailure>()));
    },
  );

  test(
    'US public listings do not fall back to the phone language or a different country',
    () async {
      messenger.setMockMethodCallHandler(
        _channel,
        (_) async => {'channel': 'appStore', 'country': 'USA', 'os': '17.5'},
      );
      final result = await LaunchUpdate.check(
        client: MockClient((request) async {
          expect(request.url.queryParameters['country'], 'US');
          return http.Response(
            jsonEncode({
              'resultCount': 1,
              'results': [
                {
                  'trackId': 6755092147,
                  'bundleId': _bundle,
                  'minimumOsVersion': '16.0',
                  'version': '0.4.9',
                },
              ],
            }),
            200,
          );
        }),
      );
      expect(result.requiredUpdate, isNull);
      expect(result.summary, contains('App Store lists 0.4.9'));
    },
  );

  Future<void> launchWith(
    WidgetTester t,
    FutureOr<LaunchUpdate?> Function() lookup,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await LocalStorageService().save([ride('1')]);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          updateChecksEnabled.overrideWithValue(true),
          launchUpdateProvider.overrideWith(
            (_) async => UpdateCheckResult(
              testFlight: true,
              listedVersion: '0.4.9 (40)',
              requiredUpdate: await lookup(),
            ),
          ),
          platformMusicProvider.overrideWithValue(FakeMusic()),
        ],
        child: const App(),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> resume(WidgetTester t) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pumpAndSettle();
  }

  // A Settings check may finish after the instructor starts another task.
  // Trigger the same explicit refresh without requiring Settings to be open.
  Future<void> manualCheck(WidgetTester t) async {
    final container = ProviderScope.containerOf(t.element(find.byType(App)));
    container.invalidate(launchUpdateProvider);
    await t.pumpAndSettle();
  }

  testWidgets(
    'returning to an open app never checks again, but a fresh launch does',
    (t) async {
      var count = 0;
      Future<LaunchUpdate?> lookup() async => ++count > 1 ? _required : null;
      await launchWith(t, lookup);
      expect(count, 1);
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await t.pageBack();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      await resume(t);
      await resume(t);
      expect(count, 1);
      expect(find.text('Classes'), findsOneWidget);
      expect(find.text('Update required'), findsNothing);

      // Dispose the application scope just as a terminated process would.
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      await launchWith(t, lookup);
      expect(count, 2);
      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('Classes'), findsNothing);
      await tap(t, 'Open TestFlight');
      expect(find.textContaining('manually'), findsOneWidget);
      await resume(t);
      expect(count, 2);
      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('Remind me next launch'), findsNothing);
      expect(find.text('Exit update preview'), findsNothing);
      expect(calls, ['open']);
    },
  );

  testWidgets('a cold start waits for one check before showing any classes', (
    t,
  ) async {
    var count = 0;
    final pending = Completer<LaunchUpdate?>();
    await launchWith(t, () {
      count++;
      return pending.future;
    });
    expect(find.text('Classes'), findsNothing);
    await resume(t);
    expect(count, 1);
    pending.complete(const LaunchUpdate(version: '1.1.0', testFlight: false));
    await t.pumpAndSettle();
    expect(find.text('Classes'), findsNothing);
    expect(find.text('Update required'), findsOneWidget);
    expect(find.text('Open App Store'), findsOneWidget);
    await resume(t);
    expect(count, 1);
    expect(find.text('Update required'), findsOneWidget);
  });

  testWidgets(
    'a mandatory launch blocks until an authoritative recheck clears it',
    (t) async {
      var count = 0;
      await launchWith(t, () async {
        if (++count == 1) return _required;
        if (count == 2) throw TimeoutException('offline');
        return null;
      });
      expect(find.text('Classes'), findsNothing);
      await tap(t, 'Check again');
      expect(find.text('Update required'), findsOneWidget);
      await tap(t, 'Check again');
      expect(find.text('Classes'), findsOneWidget);
    },
  );
  testWidgets('a manual check waits for the current class to end', (t) async {
    var count = 0;
    await launchWith(t, () async => ++count == 1 ? null : _required);
    await tap(t, 'Classes');
    await tap(t, 'Play');
    await resume(t);
    expect(count, 1);
    await manualCheck(t);
    expect(count, 2);
    expect(find.text('Update required'), findsNothing);
    expect(find.text('Play'), findsOneWidget);
    await t.tap(find.byTooltip('End class'));
    await t.pumpAndSettle();
    await tap(t, 'End class');
    expect(find.text('Update required'), findsOneWidget);
  });
  testWidgets(
    'an explicit update check respects an open draft across app switches',
    (t) async {
      var count = 0;
      await launchWith(t, () async => ++count == 1 ? null : _required);
      await tap(t, 'Create Class');
      await t.enterText(find.byType(TextField).first, 'My draft');
      await resume(t);
      expect(count, 1);
      expect(find.text('My draft'), findsOneWidget);
      await manualCheck(t);
      await resume(t);
      expect(count, 2);
      expect(find.text('My draft'), findsOneWidget);
      expect(find.text('Update required'), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'Discard');
      expect(find.text('Update required'), findsOneWidget);
    },
  );
  testWidgets(
    'a manual check respects a transfer without a new check on resume',
    (t) async {
      var count = 0;
      await launchWith(t, () async => ++count == 1 ? null : _required);
      final container = ProviderScope.containerOf(t.element(find.byType(App)));
      final finish = Completer<void>();
      final transfer = container
          .read(activityProvider.notifier)
          .transfer(() => finish.future);
      await resume(t);
      expect(count, 1);
      await manualCheck(t);
      expect(count, 2);
      expect(find.text('Classes'), findsOneWidget);
      finish.complete();
      await transfer;
      await t.pumpAndSettle();
      expect(find.text('Update required'), findsOneWidget);
    },
  );
  testWidgets('an immediate error still shows a visible retry and recovers', (
    t,
  ) async {
    var count = 0;
    await launchWith(t, () async {
      if (++count < 3) {
        throw const UpdateCheckFailure(
          'StoreKit could not verify this installation.',
        );
      }
      return null;
    });
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await tap(t, 'About Cycle Coach');
    final button = find.text('Check for updates');
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    expect(find.textContaining('StoreKit could not verify'), findsOneWidget);
    await t.tap(button);
    await t.pump();
    await t.pump(const Duration(milliseconds: 120));
    expect(find.text('Checking…'), findsOneWidget);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(count, 2);
    expect(find.textContaining('Tap to retry.'), findsOneWidget);
    await tap(t, 'Check for updates');
    expect(count, 3);
    expect(
      find.textContaining('Last TestFlight sync showed 0.4.9 (40)'),
      findsOneWidget,
    );
  });

  testWidgets(
    'an offline startup has a deadline and settings allow a manual retry',
    (t) async {
      final response = Completer<http.Response>();
      var count = 0;
      await launchWith(t, () async {
        if (++count > 1) return _required;
        return (await LaunchUpdate.check(
          client: MockClient((_) => response.future),
        )).requiredUpdate;
      });
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(find.text('Classes'), findsOneWidget);
      response.complete(http.Response(jsonEncode(feed), 200));
      await resume(t);
      expect(count, 1);
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await tap(t, 'About Cycle Coach');
      expect(
        find.textContaining('Timed out while contacting the TestFlight'),
        findsOneWidget,
      );
      await tap(t, 'Check for updates');
      expect(find.text('Update required'), findsOneWidget);
      expect(count, 2);
    },
  );
}
