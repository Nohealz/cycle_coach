import 'dart:async';
import 'dart:convert';
import 'package:cycle_coach/app.dart';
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
import 'widget_helpers.dart';

const _channel = MethodChannel('cycle_coach/updates');
const _bundle = 'com.electrotraide.cycle-coach';
const _release = {
  'latest': '0.4.10',
  'build': 42,
  'notes': 'Section totals stay visible.',
};
const _feed = {
  'bundle': _bundle,
  'schema': 1,
  'testflight': _release,
  'appStore': {'latest': '1.0.0', 'prompt': 'optional'},
};

LaunchUpdate? decide(
  Map changes, {
  String installed = '0.4.9',
  String build = '40',
  bool beta = true,
}) => LaunchUpdate.evaluate(
  {..._release, ...changes},
  testFlight: beta,
  installed: installed,
  installedBuild: build,
  os: '17.5',
  now: DateTime.utc(2026),
);

void main() {
  useTestFonts();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late String store;
  late List<String> calls;
  setUp(() {
    calls = [];
    store = 'testflight';
    PackageInfo.setMockInitialValues(
      appName: 'Cycle Coach',
      packageName: _bundle,
      version: '0.4.9',
      buildNumber: '40',
      buildSignature: '',
    );
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      if (call.method == 'source') return {'channel': store, 'os': '17.5'};
      if (call.method == 'open') return false;
      fail('unexpected action');
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test(
    'compare numeric versions and distinguish a beta rebuild from a public version',
    () {
      expect(decide({})?.level, UpdateLevel.recommended);
      expect(decide({'prompt': 'optional'})?.level, UpdateLevel.optional);
      expect(decide({}, installed: '0.4.10')?.build, 42);
      expect(decide({}, installed: '0.4.10', build: '42'), isNull);
      expect(decide({}, installed: '0.4.10', beta: false), isNull);
      expect(decide({}, installed: '0.5.0'), isNull);
      expect(
        decide({'latest': '1.0'}, installed: '1.0.0', beta: false),
        isNull,
      );
      expect(decide({'minimum': '0.4.10'})?.level, UpdateLevel.required);
      expect(decide({'minimum': '0.4.9'})?.level, UpdateLevel.recommended);
      expect(
        decide({'minimum': '0.4.9', 'minimumBuild': 41})?.level,
        UpdateLevel.required,
      );
    },
  );

  test('invalid, incompatible and expired releases never restrict access', () {
    for (final change in [
      {'latest': 'garbage'},
      {'minimum': '0.5.1'},
      {'build': -1},
      {'minimumBuild': 41},
      {'minimum': '0.4.10', 'minimumBuild': 43},
      {'prompt': 'required'},
      {'minOS': '18.0'},
      {'expiresAt': '2025-12-31T23:59:59Z'},
      {'expiresAt': 'bad'},
      {'notes': false},
    ]) {
      expect(decide(change), isNull, reason: change.toString());
    }
  });

  test(
    'a single fixed request selects the verified store and ignores bad responses',
    () async {
      Future<LaunchUpdate?> check(String data, [int status = 200]) async {
        final client = MockClient((request) async {
          expect(
            request.url.toString(),
            'https://raw.githubusercontent.com/Nohealz/cycle_coach/main/updates/ios.json',
          );
          expect(request.method, 'GET');
          return http.Response(data, status);
        });
        return LaunchUpdate.check(client: client);
      }

      expect((await check(jsonEncode(_feed)))?.destination, 'TestFlight');
      store = 'appStore';
      final update = await check(jsonEncode(_feed));
      expect(update?.destination, 'App Store');
      expect(update?.build, isNull);
      expect(update?.version, '1.0.0');
      expect(
        await check(jsonEncode({..._feed, 'bundle': 'not-this-app'})),
        isNull,
      );
      expect(await check('not json'), isNull);
      expect(await check(jsonEncode(_feed), 503), isNull);
      store = 'unknown';
      expect(await check(jsonEncode(_feed)), isNull);
    },
  );

  Future<void> launchWith(
    WidgetTester t,
    Future<LaunchUpdate?> check, {
    Size size = const Size(390, 844),
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    await LocalStorageService().save([ride('1')]);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          launchUpdateProvider.overrideWith((_) => check),
          musicProvider.overrideWithValue(FakeMusic()),
        ],
        child: const App(),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> resume(WidgetTester t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
  }

  testWidgets(
    'check once on launch, never on resume, navigating or reopening a paused class',
    (t) async {
      var requests = 0;
      final check = LaunchUpdate.check(
        client: MockClient((request) async {
          requests++;
          return http.Response(jsonEncode(_feed), 200);
        }),
      );
      await launchWith(t, check);
      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Section totals stay visible.'), findsOneWidget);
      await tap(t, 'Remind me next launch');
      await resume(t);
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'Classes');
      await tap(t, 'Play');
      await resume(t);
      await t.pump(const Duration(hours: 3));
      await t.pumpAndSettle();
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Update available'), findsNothing);
      expect(requests, 1);
      expect(calls, ['source']);
    },
  );

  testWidgets(
    'optional home banner opens release notes and stays away during a session',
    (t) async {
      await launchWith(
        t,
        Future.value(decide({'prompt': 'optional'}, beta: false)),
      );
      await tap(t, 'Update available');
      expect(find.text('Open App Store'), findsOneWidget);
      await tap(t, 'Close');
      await tap(t, 'Classes');
      await tap(t, 'Play');
      await t.pageBack();
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Current class'), findsOneWidget);
      expect(find.text('Update available'), findsNothing);
    },
  );

  testWidgets(
    'required update has no bypass and handles a missing TestFlight app',
    (t) async {
      await launchWith(
        t,
        Future.value(decide({'minimum': '0.4.10'})),
        size: const Size(320, 568),
      );
      expect(find.text('Update required'), findsOneWidget);
      expect(find.text('Remind me next launch'), findsNothing);
      expect(find.text('Classes'), findsNothing);
      await tap(t, 'Open TestFlight');
      expect(find.textContaining('manually'), findsOneWidget);
      await resume(t);
      expect(find.text('Update required'), findsOneWidget);
      expect(calls, ['open']);
    },
  );

  testWidgets(
    'timeout opens offline and a late mandatory response cannot interrupt the editor',
    (t) async {
      final response = Completer<http.Response>();
      final check = LaunchUpdate.check(
        client: MockClient((_) => response.future),
      );
      await launchWith(t, check);
      await t.pump(const Duration(seconds: 3));
      await t.pumpAndSettle();
      await tap(t, 'Create Class');
      response.complete(
        http.Response(
          jsonEncode({
            ..._feed,
            'testflight': {..._release, 'minimum': '0.4.10'},
          }),
          200,
        ),
      );
      await t.pumpAndSettle();
      await resume(t);
      expect(find.text('Class name'), findsOneWidget);
      expect(find.text('Update required'), findsNothing);
      expect(calls, ['source']);
    },
  );
}
