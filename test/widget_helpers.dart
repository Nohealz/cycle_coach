import 'dart:io';
import 'dart:convert';
import 'package:cycle_coach/shared/music/music_terms.dart';
import 'package:cycle_coach/app.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'fixtures.dart';

Future<void> tap(WidgetTester t, String label) async {
  if (find.text(label).evaluate().isEmpty) {
    await t.scrollUntilVisible(
      find.text(label),
      160,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 8,
    );
  }
  final item = find.text(label).first;
  if (item.hitTestable().evaluate().isEmpty) {
    await t.ensureVisible(item);
    await t.pumpAndSettle();
  }
  await t.tap(item);
  await t.pumpAndSettle();
}

Future<void> openPlayerFromHome(WidgetTester t) async {
  expect(find.text('Cycle Coach'), findsOneWidget);
  await tap(t, 'Play');
  expect(find.byTooltip('End class'), findsOneWidget);
}

// Most existing workflow tests start after connection. Consent and migration
// tests opt into a real fresh install instead.
String acceptedSettings([String? prefs]) => jsonEncode(<String, dynamic>{
  'musicTerms': {
    'revision': musicTermsRevision,
    'acceptedAt': '2026-01-02T13:01:00.000Z',
  },
  if (prefs != null) ...jsonDecode(prefs) as Map<String, dynamic>,
});

Future<FakeMusic> launch(
  WidgetTester t, {
  Size size = const Size(390, 844),
  bool empty = false,
  bool accepted = true,
  List<Ride>? rides,
  FakeMusic? music,
  String? prefs,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({
    if (accepted)
      PreferenceStore.key: acceptedSettings(prefs)
    else if (prefs != null)
      PreferenceStore.key: prefs,
  });
  music ??= FakeMusic();
  if (!empty) await LocalStorageService().save(rides ?? [ride('1'), ride('2')]);
  await t.pumpWidget(
    ProviderScope(
      overrides: [platformMusicProvider.overrideWithValue(music)],
      child: const App(),
    ),
  );
  await t.pumpAndSettle();
  return music;
}

void useTestFonts() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final root = Platform.environment['FLUTTER_ROOT'];
    if (root == null) return;
    for (final font in [
      'roboto-regular.ttf',
      'roboto-medium.ttf',
      'roboto-bold.ttf',
      'materialicons-regular.otf',
    ]) {
      final file = File('$root/bin/cache/artifacts/material_fonts/$font');
      if (!file.existsSync()) continue;
      final loader = FontLoader(
        font.startsWith('roboto') ? 'Roboto' : 'MaterialIcons',
      );
      loader.addFont(file.readAsBytes().then((b) => ByteData.view(b.buffer)));
      await loader.load();
    }
  });
}
