import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoSearchTextField;
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/features/create_class/presentation/song_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cycle_coach/app.dart';
import 'package:cycle_coach/main_preview.dart';
import 'package:cycle_coach/preview/preview_library.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'fixtures.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';

class FakeDevice implements DeviceLibrary {
  bool settings = false;
  PickedSongs? result;
  List<Entry>? accepted;

  @override
  Future<void> openSettings() async {
    settings = true;
  }

  @override
  Future<PickedSongs?> pick({required bool single}) async => result;
  @override
  Future<Uint8List?> artwork(String id) async => null;
}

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

Future<FakeMusic> launch(
  WidgetTester t, {
  Size size = const Size(390, 844),
  bool empty = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final music = FakeMusic();
  if (!empty) await LocalStorageService().save([ride('1'), ride('2')]);
  await t.pumpWidget(
    ProviderScope(
      overrides: [musicProvider.overrideWithValue(music)],
      child: const App(),
    ),
  );
  await t.pumpAndSettle();
  return music;
}

void main() {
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
  testWidgets(
    'launch, create sample, check the queue, rehearse without music',
    (t) async {
      final music = await launch(t, empty: true);
      expect(find.text('Create Class'), findsOneWidget);
      await tap(t, 'Try sample class');
      await t.tap(find.byTooltip('Check class'));
      await t.pumpAndSettle();
      expect(find.text('Class check complete'), findsOneWidget);
      await tap(t, 'Done');
      await tap(t, 'Play');
      expect(music.current, isNull);
      expect(find.text('Pause'), findsOneWidget);
      await tap(t, 'Pause');
      expect((await LocalStorageService().load()).single.entries.length, 4);
    },
  );
  for (final size in [
    const Size(375, 667),
    const Size(390, 844),
    const Size(320, 568),
    const Size(667, 375),
  ]) {
    testWidgets('player fits and Play is reachable at $size', (t) async {
      await launch(t, size: size);
      await tap(t, 'Classes');
      await tap(t, 'Play');
      expect(t.takeException(), isNull);
      expect(find.text('Play').hitTestable(), findsOneWidget);
    });
  }
  testWidgets(
    'landscape shows cue, countdown and transport without scrolling',
    (t) async {
      await launch(t, empty: true);
      await tap(t, 'Try sample class');
      for (final size in [
        const Size(667, 375),
        const Size(844, 390),
        const Size(932, 430),
      ]) {
        t.view.physicalSize = size;
        await t.pumpAndSettle();
        expect(find.text('Play').hitTestable(), findsOneWidget);
        expect(find.text('NOW').hitTestable(), findsOneWidget);
        expect(find.text('NEXT CUE').hitTestable(), findsOneWidget);
        expect(
          find.text('Relax your shoulders').first.hitTestable(),
          findsOneWidget,
        );
        expect(
          t.getCenter(find.text('Play')).dx,
          lessThan(t.getCenter(find.text('NEXT CUE')).dx),
        );
      }
      await t.tap(find.byTooltip('Forward 10 seconds'));
      await t.pumpAndSettle();
      expect(find.text('00:10').hitTestable(), findsNWidgets(2));
    },
  );

  testWidgets('changing section while playing stops the old song', (t) async {
    final music = await launch(t);
    await tap(t, 'Open player');
    await tap(t, 'Play');
    expect(music.current, 'A1');
    expect(music.playing, true);
    await tap(t, 'Post');
    expect(find.text('Track C1'), findsOneWidget);
    expect(music.playing, false);
    expect(music.current, isNull);
  });
  testWidgets('reset and discard preserve saved records', (t) async {
    await launch(t);
    await tap(t, 'Classes');
    await tap(t, 'Edit');
    final before = await LocalStorageService().load();
    await t.scrollUntilVisible(
      find.text('Start Over'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(t, 'Start Over');
    await t.tap(find.widgetWithText(FilledButton, 'Start Over').last);
    await t.pumpAndSettle();
    await t.tap(find.byType(BackButton).last);
    await t.pumpAndSettle();
    await tap(t, 'Discard');
    final after = await LocalStorageService().load();
    expect(after.last.entries.first.cues.single.title, 'Climb');
    expect(after.first.entries.first.cues, before.first.entries.first.cues);
    expect(find.text('Ride 1'), findsOneWidget);
  });
  testWidgets('section title clear of switch and actions, cue controls fit', (
    t,
  ) async {
    await launch(t);
    await tap(t, 'Classes');
    await tap(t, 'Edit');
    final label = t.getRect(find.text('Pre-Workout'));
    expect(label.overlaps(t.getRect(find.byType(Switch).first)), false);
    expect(label.overlaps(t.getRect(find.text('Add Song').first)), false);
    final icon = find.byTooltip('Edit cues').first;
    await t.ensureVisible(icon);
    await t.tap(icon);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.byTooltip('Forward 10 seconds').hitTestable(), findsOneWidget);
    await tap(t, 'Mark cue');
    await t.enterText(find.byType(TextField).first, 'Start');
    await tap(t, 'Save');
    await tap(t, 'Done');
    await tap(t, 'Save');
    await tap(t, 'Classes');
    expect(
      (await LocalStorageService().load()).first.entries.first.cues.first.title,
      'Start',
    );
  });
  testWidgets('create with music library, save and duplicate', (t) async {
    await launch(t, empty: true);
    await tap(t, 'Create Class');
    await t.enterText(find.byType(TextField).first, 'Morning ride');
    await tap(t, 'Add Song');
    await tap(t, 'Connect');
    await tap(t, 'Track A');
    await tap(t, 'Add (1)');
    await tap(t, 'Save');
    await tap(t, 'Classes');
    expect(find.text('Morning ride'), findsOneWidget);
    await t.tap(find.byTooltip('Class options'));
    await t.pumpAndSettle();
    await tap(t, 'Duplicate');
    final saved = await LocalStorageService().load();
    expect(saved.length, 2);
    expect(saved.first.entries.first.song.appleMusicId, 'A');
    expect(
      saved.first.entries.first.song.id,
      isNot(saved.last.entries.first.song.id),
    );
  });
  testWidgets('phone preview preserves a draft across sizes and rotation', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1080, 770);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final library = PreviewLibrary(PreviewClock(() => Duration.zero));
    await t.pumpWidget(previewApp(library));
    await t.pumpAndSettle();
    await tap(t, 'Create Class');
    await t.enterText(find.byType(TextField).first, 'Phone draft');
    for (final size in [
      const Size(375, 667),
      const Size(390, 844),
      const Size(393, 852),
      const Size(430, 932),
      const Size(402, 874),
      const Size(420, 912),
      const Size(440, 956),
      const Size(466, 678),
      const Size(951, 669),
    ]) {
      await t.tap(find.textContaining('iPhone ').first);
      await t.pumpAndSettle();
      await tap(t, '${size.width.toInt()} × ${size.height.toInt()}');
      expect(t.getSize(find.byType(Scaffold).last), size);
      await tap(t, 'Rotate');
      expect(t.getSize(find.byType(Scaffold).last), size.flipped);
      expect(find.text('Phone draft'), findsOneWidget);
      await tap(t, 'Rotate');
    }
    await t.tap(find.textContaining('iPhone ').first);
    await t.pumpAndSettle();
    await tap(t, '402 × 874');
    await tap(t, '12×');
    expect(library.clock.speed, 12);
    await tap(t, 'Add Song');
    await t.tap(find.byType(Switch).first);
    await t.pumpAndSettle();
    await tap(t, 'Open test library');
    expect(find.text('Retry'), findsOneWidget);
    await t.tap(find.byType(Switch).first);
    await t.pumpAndSettle();
    await tap(t, 'Retry');
    await tap(t, 'Morning Arc');
    await tap(t, 'Playlists');
    await tap(t, 'Sprint intervals');
    await tap(t, 'Dash to Dawn');
    await t.enterText(find.byType(CupertinoSearchTextField), 'ridge');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    await tap(t, 'Ridgeline (Long Ascent Mix)');
    await tap(t, 'Add (3)');
    await tap(t, 'Save');
    await tap(t, 'Open player');
    final saved = (await LocalStorageService().load()).single;
    expect(saved.name, 'Phone draft');
    expect(saved.entries.map((e) => e.song.appleMusicId), [
      'arc',
      'dash',
      'ridge',
    ]);
    await tap(t, 'Play');
    expect((await library.position()).playing, isTrue);
    t.view.physicalSize = const Size(440, 720);
    await t.pumpAndSettle();
    expect(find.text('Pause').hitTestable(), findsOneWidget);
    await tap(t, 'Pause');
  });
  testWidgets(
    'native permission denial, Settings, resume and system selection',
    (t) async {
      final music = FakeMusic()..denied = true;
      final phone = FakeDevice();
      music.device = phone;
      await t.pumpWidget(
        ProviderScope(
          overrides: [musicProvider.overrideWithValue(music)],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: FilledButton(
                  onPressed: () async {
                    phone.accepted = await Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SongPicker()),
                    );
                  },
                  child: const Text('Open picker'),
                ),
              ),
            ),
          ),
        ),
      );
      await tap(t, 'Open picker');
      expect(find.text('Library access is off'), findsOneWidget);
      await tap(t, 'Open Settings');
      expect(phone.settings, isTrue);
      music.denied = false;
      music.granted = true;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      await tap(t, 'Track A');
      await tap(t, 'Open iPhone music picker');
      expect(find.text('Add (1)'), findsOneWidget);
      music.denied = true;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('Library access is off'), findsOneWidget);
      expect(find.text('Add (1)'), findsNothing);
      expect(find.text('Track A'), findsNothing);
      music.denied = false;
      await tap(t, 'Check access');
      await tap(t, 'Track A');
      phone.result = (tracks: [track('A'), track('B')], skipped: 0);
      await tap(t, 'Open iPhone music picker');
      await tap(t, 'Add (2)');
      expect(phone.accepted!.map((e) => e.song.appleMusicId), ['A', 'B']);
    },
  );
  testWidgets(
    'select all in a playlist, clear, and use demo without a connection',
    (t) async {
      final music = await launch(t, empty: true);
      await tap(t, 'Create Class');
      await tap(t, 'Add Song');
      await tap(t, 'Use silent demo tracks');
      await tap(t, 'Warm-up');
      expect(find.text('Add (1)'), findsOneWidget);
      expect(music.current, isNull);
      await tap(t, 'Clear');
      await tap(t, 'Library');
      await tap(t, 'Connect');
      await tap(t, 'Playlists');
      await tap(t, 'My playlist');
      await tap(t, 'Select all');
      expect(find.text('Add (2)'), findsOneWidget);
      await tap(t, 'Deselect all');
      expect(find.text('Add (2)'), findsNothing);
    },
  );
  testWidgets('copy pastes once with independent cues', (t) async {
    await launch(t);
    await tap(t, 'Classes');
    await tap(t, 'Edit');
    final options = find.byTooltip('Track options').first;
    await t.ensureVisible(options);
    await t.tap(options);
    await t.pumpAndSettle();
    await tap(t, 'Copy song');
    await tap(t, 'Paste Song');
    expect(find.text('Paste Song'), findsNothing);
    await tap(t, 'Save');
    await tap(t, 'Classes');
    final saved = (await LocalStorageService().load()).first.entries.toList();
    expect(saved.length, 4);
    expect(saved.first.cues.single.id, isNot(saved[1].cues.single.id));
  });
}
