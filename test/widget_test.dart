import 'widget_helpers.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:cycle_coach/features/class_player/presentation/cue_display.dart';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoSearchTextField;
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/features/create_class/presentation/song_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cycle_coach/main_preview.dart';
import 'package:cycle_coach/preview/preview_library.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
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
  Future<Uint8List?> artwork(String id, {String? librarySongId}) async => null;
}

void main() {
  useTestFonts();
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
  testWidgets('Home edits the last saved class and checks it before Play', (
    t,
  ) async {
    final music = await launch(t);
    music.granted = true;
    await tap(t, 'Classes');
    await t.tap(find.text('Edit').last);
    await t.pumpAndSettle();
    expect(find.text('Ride 2'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'Evening hills');
    await tap(t, 'Save');
    await tap(t, 'Home');

    expect(find.text('Ready to ride?'), findsNothing);
    expect(find.text('Open player'), findsNothing);
    expect(find.text('LAST EDITED'), findsOneWidget);
    expect(find.text('Evening hills'), findsOneWidget);
    await tap(t, 'Edit');
    expect(find.text('Evening hills'), findsOneWidget);
    expect(find.text('1. Track A2'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(music.checked, isEmpty);
    await openPlayerFromHome(t);
    expect(music.checked, ['A2', 'B2', 'C2']);
    expect(music.calls, isEmpty);
    expect(find.text('Play').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'Home actions fit side by side with larger text on a small phone',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await launch(t, size: const Size(320, 568));
      final play = find.text('Play').hitTestable();
      final edit = find.text('Edit').hitTestable();
      expect(play, findsOneWidget);
      expect(edit, findsOneWidget);
      expect(t.getCenter(play).dx, lessThan(t.getCenter(edit).dx));
      expect(t.getCenter(play).dy, closeTo(t.getCenter(edit).dy, 1));
    },
  );

  for (final size in [
    const Size(375, 667),
    const Size(390, 844),
    const Size(320, 568),
    const Size(667, 375),
  ]) {
    testWidgets(
      'Classes checks without starting audio and Play fits at $size',
      (t) async {
        final music = await launch(t, size: size);
        music.granted = true;
        music.seconds = 5;
        await tap(t, 'Classes');
        await tap(t, 'Play');
        expect(t.takeException(), isNull);
        expect(music.checked, ['A1', 'B1', 'C1']);
        expect(music.requests, 0);
        expect(music.calls, isEmpty);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Start Workout'), findsNothing);
        expect(find.text('Play').hitTestable(), findsOneWidget);
        await tap(t, 'Play');
        expect(music.checked, hasLength(3));
        expect(music.calls, ['load A1', 'play']);
        expect(find.text('Pause').hitTestable(), findsOneWidget);
        await tap(t, 'Pause');
      },
    );
  }
  testWidgets(
    'post repeat defaults on and can be saved separately from pre and autoplay',
    (t) async {
      await launch(t, size: const Size(320, 568));
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await tap(t, 'Playback');
      expect(find.text('Start Workout fade'), findsNothing);
      await tap(t, 'Start cooldown automatically');
      await tap(t, 'Repeat post-workout');
      final store = PreferenceStore();
      addTearDown(store.dispose);
      await store.ready;
      expect(store.current.get(Pref.loopPost), isFalse);
      expect(store.current.get(Pref.loopPre), isTrue);
      expect(store.current.get(Pref.startPost), isFalse);
    },
  );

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

  testWidgets('browsing other sections and returning keeps live audio', (
    t,
  ) async {
    final music = await launch(t);
    music.seconds = 12;
    await openPlayerFromHome(t);
    await tap(t, 'Play');
    expect(music.current, 'A1');
    expect(music.playing, true);
    await tap(t, 'Post');
    expect(find.text('Track C1'), findsOneWidget);
    expect(music.playing, true);
    expect(music.current, 'A1');
    await tap(t, 'Back to Live');
    expect(find.text('Track A1'), findsOneWidget);
    expect(music.calls, ['load A1', 'play']);
    await tap(t, 'Pause');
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
  for (final colors in [true, false]) {
    testWidgets('Add Song matches each section heading with colors $colors', (
      t,
    ) async {
      await launch(t, empty: true, prefs: '{"colors":$colors}');
      await tap(t, 'Create Class');
      final labels = find.text('Add Song');
      expect(labels, findsNWidgets(PlaylistKind.values.length));
      for (final kind in PlaylistKind.values) {
        final heading = t.widget<Text>(find.text(kind.title));
        final button = find
            .ancestor(
              of: labels.at(kind.index),
              matching: find.byType(Material),
            )
            .first;
        expect(
          t.widget<Material>(button).color,
          heading.style!.color,
          reason: kind.title,
        );
      }
    });
  }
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
    await t.tap(find.byTooltip('Forward 10 seconds'));
    await t.pumpAndSettle();
    await tap(t, 'Mark cue');
    expect(find.text('Marked 1 at 00:10'), findsOneWidget);
    expect(t.testTextInput.isVisible, isFalse);
    await tap(t, '1');
    await t.tap(find.byTooltip('Adjust cue time'));
    await t.pumpAndSettle();
    expect(
      t.widget<Slider>(find.byKey(const ValueKey('cue-time-slider'))).value,
      10,
    );
    await tap(t, 'Save');
    await t.tap(find.byTooltip('Edit cue').first);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'Start');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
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
  testWidgets('phone preview starts immediately and loops just the cooldown', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1080, 940);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({PreferenceStore.key: '{"fade":8}'});
    var now = Duration.zero;
    await t.pumpWidget(previewApp(PreviewLibrary(PreviewClock(() => now))));
    await t.pumpAndSettle();
    await tap(t, 'Try sample class');
    await tap(t, 'Play');
    expect(find.textContaining('s fade'), findsNothing);
    await tap(t, 'Start Workout');
    expect(find.text('Seated push'), findsOneWidget);
    Future<void> advance(int seconds) async {
      now += Duration(seconds: seconds);
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpAndSettle();
    }

    await advance(210);
    expect(find.text('Start the climb'), findsOneWidget);
    await advance(240);
    await advance(100);
    expect(find.text('Slow the pedals'), findsOneWidget);
    expect(find.text('REPEAT'), findsOneWidget);
    expect(find.text('Post-workout repeats'), findsOneWidget);
    await advance(80);
    expect(find.text('Easy spin'), findsOneWidget);
    expect(find.text('Seated push'), findsNothing);
    await tap(t, 'Post-workout repeats');
    await tap(t, 'Turn off');
    await advance(180);
    expect(find.text('Replay'), findsOneWidget);
    await t.tap(find.byTooltip('End class'));
    await t.pumpAndSettle();
    expect(find.text('End class?'), findsNothing);
    expect(find.text('Play'), findsOneWidget);
    final store = PreferenceStore();
    addTearDown(store.dispose);
    await store.ready;
    expect(store.current.get(Pref.loopPost), isFalse);
    expect(store.current.get(Pref.loopPre), isTrue);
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
    expect(find.bySemanticsLabel('Rotate'), findsOneWidget);
    expect(find.bySemanticsLabel('Silent library'), findsOneWidget);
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
    await tap(t, 'I agree');
    await tap(t, 'Connect test library');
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
    expect(find.text('No matching songs in this playlist.'), findsOneWidget);
    await tap(t, 'Songs');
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
      SharedPreferences.setMockInitialValues({
        PreferenceStore.key: acceptedSettings(),
      });
      final music = FakeMusic()..denied = true;
      final phone = FakeDevice();
      music.device = phone;
      await t.pumpWidget(
        ProviderScope(
          overrides: [platformMusicProvider.overrideWithValue(music)],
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
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('My playlist'), findsOneWidget);
      expect(find.text('Select all'), findsNothing);
    },
  );
  testWidgets(
    'opening another saved class keeps the active session first on Home',
    (t) async {
      final music = await launch(t);
      music.seconds = 12;
      await tap(t, 'Classes');
      final active = find.text('Play').last;
      await t.ensureVisible(active);
      await t.tap(active);
      await t.pumpAndSettle();
      await tap(t, 'Play');
      await t.tap(find.byType(BackButton).first);
      await t.pumpAndSettle();
      expect(find.byTooltip('Class options'), findsOneWidget);
      expect(find.text('Back to Live'), findsOneWidget);
      await t.tap(find.byType(BackButton).first);
      await t.pumpAndSettle();
      expect(find.text('Current class'), findsOneWidget);
      expect(find.textContaining('Track 1 of 3'), findsOneWidget);
      expect(find.text('Ride 2'), findsWidgets);
      expect(find.text('Ride 1'), findsNothing);
      expect(find.text('Edit'), findsNothing);
      expect(find.text('Back to Live'), findsOneWidget);
      final calls = [...music.calls];
      await tap(t, 'Back to Live');
      expect(music.playing, isTrue);
      expect(music.calls, calls);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'picker shows destination and renumbers selections in tap order',
    (t) async {
      await launch(t, empty: true);
      await tap(t, 'Create Class');
      await tap(t, 'Add Song');
      await tap(t, 'Use silent demo tracks');
      expect(find.text('Pre-Workout'), findsOneWidget);
      await tap(t, 'Cadence push');
      await tap(t, 'Rolling hills');
      await tap(t, 'Warm-up');
      expect(
        t.getCenter(find.text('1')).dy,
        closeTo(t.getCenter(find.text('Cadence push')).dy, 16),
      );
      expect(
        t.getCenter(find.text('3')).dy,
        closeTo(t.getCenter(find.text('Warm-up')).dy, 16),
      );
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Discard selection?'), findsOneWidget);
      await tap(t, 'Cancel');
      expect(find.text('Add (3)'), findsOneWidget);
      await tap(t, 'Cadence push');
      expect(find.text('3'), findsNothing);
      expect(
        t.getCenter(find.text('1')).dy,
        closeTo(t.getCenter(find.text('Rolling hills')).dy, 16),
      );
      await tap(t, 'Add (2)');
      expect(find.textContaining('1. Rolling hills'), findsOneWidget);
      expect(find.textContaining('2. Warm-up'), findsOneWidget);
    },
  );

  testWidgets(
    'track options name the song and cancelling removal keeps its cue',
    (t) async {
      await launch(t);
      await tap(t, 'Classes');
      await tap(t, 'Edit');
      await t.tap(find.byTooltip('Track options').first);
      await t.pumpAndSettle();
      expect(find.text('Track A1'), findsOneWidget);
      await tap(t, 'Remove');
      expect(find.text('Remove song?'), findsOneWidget);
      await tap(t, 'Cancel');
      await t.tap(find.byTooltip('Edit cues').first);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Delete cue'));
      await t.pumpAndSettle();
      expect(find.text('Delete cue?'), findsOneWidget);
      await tap(t, 'Cancel');
      expect(find.text('Climb'), findsOneWidget);
      await t.tap(find.byTooltip('Delete cue'));
      await t.pumpAndSettle();
      await tap(t, 'Delete');
      expect(find.text('Climb'), findsNothing);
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
    // The first visible Paste Song may be in Workout on a small display.
    final paste = find.descendant(
      of: find.byKey(const ValueKey(PlaylistKind.pre)),
      matching: find.text('Paste Song'),
    );
    await t.scrollUntilVisible(
      paste,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    await t.tap(paste);
    await t.pumpAndSettle();
    expect(find.text('Paste Song'), findsNothing);
    await tap(t, 'Save');
    await tap(t, 'Classes');
    final saved = (await LocalStorageService().load()).first.entries.toList();
    expect(saved.length, 4);
    expect(saved.first.song.appleMusicId, saved[1].song.appleMusicId);
    expect(saved.first.song.id, isNot(saved[1].song.id));
    expect(saved.first.cues.single.id, isNot(saved[1].cues.single.id));
  });
  testWidgets(
    'confirming the class name keeps the keyboard away after a picker',
    (t) async {
      await launch(t, empty: true);
      await tap(t, 'Create Class');
      final field = find.byType(TextField).first;
      await t.enterText(field, 'Wednesday');
      await t.pumpAndSettle();
      await tap(t, 'OK');
      expect(t.testTextInput.isVisible, isFalse);
      await tap(t, 'Add Song');
      await tap(t, 'Connect');
      await tap(t, 'Track A');
      await tap(t, 'Add (1)');
      expect(t.testTextInput.isVisible, isFalse);
      expect(find.text('OK'), findsNothing);
      await t.tap(field);
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isTrue);
      await t.enterText(field, 'Thursday');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isFalse);
      expect(find.text('Thursday'), findsOneWidget);
    },
  );
  testWidgets(
    'saving a pre-start cue returns immediately without starting playback',
    (t) async {
      final music = await launch(t);
      music.seconds = 5;
      await openPlayerFromHome(t);
      await tap(t, 'Post');
      await tap(t, 'Climb');
      await t.enterText(find.byType(TextField).first, 'Cool down');
      await tap(t, 'Save');
      final saved = (await LocalStorageService().load()).firstWhere(
        (r) => r.id == '1',
      );
      expect(saved.entries.last.cues.single.title, 'Cool down');
      expect(find.text('Back to Live'), findsNothing);
      expect(find.text('NOW'), findsNothing);
      expect(find.text('NEXT CUE'), findsOneWidget);
      expect(music.calls, isEmpty);
      expect(music.playing, false);
    },
  );
  testWidgets(
    'locked transport, mini player, rejoin and confirmed end share one session',
    (t) async {
      final music = await launch(t);
      music.seconds = 8;
      await openPlayerFromHome(t);
      await tap(t, 'Play');
      final stop = find.byIcon(Icons.stop_circle_rounded);
      Color? stopColor() => IconTheme.of(t.element(stop)).color;
      expect(stopColor(), const Color(0xffff5c5c));
      await t.tap(find.byTooltip('Lock controls'));
      await t.pumpAndSettle();
      expect(stopColor(), const Color(0x73ff5c5c));
      await t.tap(find.byTooltip('End class'));
      await t.pumpAndSettle();
      expect(find.text('End class?'), findsNothing);
      await t.tap(find.byType(BackButton).first);
      await t.pumpAndSettle();
      expect(find.byTooltip('Return to unlock'), findsOneWidget);
      expect(music.playing, true);
      await tap(t, 'Live · Track A1');
      await t.tap(find.byTooltip('Unlock controls'));
      await t.pumpAndSettle();
      expect(music.calls, ['load A1', 'play']);
      await t.tap(find.byTooltip('End class'));
      await t.pumpAndSettle();
      await tap(t, 'End class');
      expect(find.text('Play'), findsOneWidget);
      expect(find.byTooltip('Resume live class'), findsNothing);
      expect(music.playing, false);
      expect(music.awake, false);
      expect(music.calls, ['load A1', 'play', 'stop']);
    },
  );
  testWidgets('settings open as a compact overview on a small phone', (
    t,
  ) async {
    await launch(t, size: const Size(320, 568));
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();

    for (final title in [
      'Music & connections',
      'Playback',
      'Coaching cues',
      'Display & accessibility',
      'Library & data',
      'About Cycle Coach',
    ]) {
      expect(find.text(title).hitTestable(), findsOneWidget);
    }
    expect(find.byType(SwitchListTile), findsNothing);
    expect(find.text('Delete all class data'), findsNothing);
    expect(find.text('Troubleshooting'), findsNothing);

    await tap(t, 'Coaching cues');
    await tap(t, 'Pulse before a cue');
    expect(find.text('Pulse begins'), findsNothing);
    expect(find.text('Animate cue changes'), findsOneWidget);
    await tap(t, 'Coaching cues');
    expect(find.text('Animate cue changes'), findsNothing);
    await tap(t, 'Coaching cues');
    expect(find.text('Pulse begins'), findsNothing);
    expect(find.text('Animate cue changes'), findsOneWidget);

    await t.tap(find.byType(BackButton).first);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsNothing);
    await tap(t, 'Coaching cues');
    expect(find.text('Pulse begins'), findsNothing);
    expect(find.text('Animate cue changes'), findsOneWidget);
  });

  testWidgets('opening the last settings group reveals it on compact screens', (
    t,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'Cycle Coach',
      packageName: 'cycle_coach',
      version: '0.5.0',
      buildNumber: '124',
      buildSignature: '',
    );
    await launch(
      t,
      size: const Size(375, 667),
      rides: [
        Ride(
          id: 'class-a',
          name: 'Intervals',
          createdAt: DateTime(2025),
          updatedAt: DateTime(2025),
          sections: {
            PlaylistKind.workout: [track('a')],
          },
        ),
      ],
    );
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await tap(t, 'About Cycle Coach');
    expect(find.text('Troubleshooting').hitTestable(), findsOneWidget);
    await tap(t, 'Troubleshooting');
    expect(find.text('During rehearsal').hitTestable(), findsOneWidget);
    await tap(t, 'Library & data');
    expect(
      find.text('1 class  ·  1 song  ·  1 cue').hitTestable(),
      findsOneWidget,
    );
    expect(find.text('Back up or restore').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'settings groups expand independently and keep backup reachable',
    (t) async {
      PackageInfo.setMockInitialValues(
        appName: 'Cycle Coach',
        packageName: 'cycle_coach',
        version: '0.5.0',
        buildNumber: '124',
        buildSignature: '',
      );
      await launch(t);
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await tap(t, 'About Cycle Coach');
      expect(find.text('Version 0.5.0 (124)'), findsOneWidget);
      expect(find.text('Troubleshooting'), findsOneWidget);
      expect(find.text('Missing music'), findsNothing);
      await tap(t, 'Troubleshooting');
      expect(find.text('Missing music'), findsOneWidget);
      await tap(t, 'Library & data');
      expect(find.text('Missing music'), findsOneWidget);
      await tap(t, 'Back up or restore');
      expect(find.text('Copy backup (2)'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Back up or restore'), findsOneWidget);
      await tap(t, 'Library & data');
      expect(find.text('Delete all class data'), findsNothing);
      expect(find.text('Missing music'), findsOneWidget);
      await tap(t, 'About Cycle Coach');
      expect(find.text('Troubleshooting'), findsNothing);
    },
  );

  for (final (section, title, pref, large, extraLarge) in [
    (
      'Display & accessibility',
      'Player text size',
      Pref.playerSize,
      1.12,
      1.25,
    ),
    ('Coaching cues', 'Cue text size', Pref.cueSize, 1.2, 1.4),
  ]) {
    testWidgets('$title distinguishes Large from Extra large', (t) async {
      await launch(t, prefs: '{"${pref.key}":$large}');
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await tap(t, section);
      await tap(t, title);
      final choices = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(ListTile),
      );
      final tiles = t.widgetList<ListTile>(choices);
      expect(tiles.map((tile) => (tile.title as Text).data), [
        'Small',
        'Medium',
        'Large',
        'Extra large',
      ]);
      expect(tiles.elementAt(2).selected, isTrue);
      await tap(t, 'Extra large');
      expect(find.text('Extra large'), findsOneWidget);
      final store = PreferenceStore();
      addTearDown(store.dispose);
      await store.ready;
      expect(store.current.get(pref), extraLarge);
    });
  }

  testWidgets('display settings can be changed without interrupting a class', (
    t,
  ) async {
    final music = await launch(t);
    music.seconds = 6;
    await openPlayerFromHome(t);
    await tap(t, 'Play');
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Settings'));
    await t.pumpAndSettle();
    await tap(t, 'Display & accessibility');
    expect(music.awake, isTrue);
    await tap(t, 'Keep screen awake during class');
    expect(music.awake, isFalse);
    await tap(t, 'Studio dim mode');
    await tap(t, 'Reduce motion');
    expect(
      MediaQuery.disableAnimationsOf(t.element(find.text('Reduce motion'))),
      isTrue,
    );
    await tap(t, 'Display & accessibility');
    expect(find.text('Studio dim mode'), findsNothing);
    expect(music.calls, ['load A1', 'play']);
    await t.tap(find.byTooltip('Pause live class'));
    await t.pumpAndSettle();
    expect(music.playing, isFalse);
  });

  testWidgets(
    'settings disconnect is local and reconnect preserves the class list',
    (t) async {
      final music = await launch(t, size: const Size(320, 568));
      music.granted = true;
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await tap(t, 'Music & connections');
      await tap(t, 'Disconnect');
      await t.tap(find.text('Disconnect').last);
      await t.pumpAndSettle();
      expect(find.text('Disconnected'), findsOneWidget);
      await tap(t, 'Reconnect');
      expect(find.text('Connected'), findsOneWidget);
      expect((await LocalStorageService().load()).length, 2);
      expect(music.calls, isEmpty);
    },
  );
  testWidgets('silent rehearsal of an Apple library class uses no audio', (
    t,
  ) async {
    final music = await launch(t);
    await tap(t, 'Classes');
    await tap(t, 'Rehearse silently');
    await tap(t, 'Play');
    expect(find.text('SILENT REHEARSAL'), findsOneWidget);
    await tap(t, 'Pause');
    expect(music.calls, isEmpty);
  });
  testWidgets(
    'cue emphasis begins at ten, pulses at five and yields to track details',
    (t) async {
      final music = await launch(t);
      music.seconds = 31;
      await openPlayerFromHome(t);
      await tap(t, 'Play');
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpAndSettle();
      expect(find.text('Follow the track'), findsNothing);
      Color? color() {
        final card = find
            .ancestor(
              of: find.text('NEXT CUE'),
              matching: find.byType(Container),
            )
            .first;
        return (t.widget<Container>(card).decoration! as BoxDecoration).color;
      }

      final normal = color();
      music.seconds = 35;
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpAndSettle();
      final warning = color();
      expect(warning, isNot(normal));
      music.seconds = 40;
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 800));
      expect(color(), isNot(warning));
      music.seconds = 45;
      await t.pump(const Duration(milliseconds: 300));
      await t.pumpAndSettle();
      expect(find.text('NEXT TRACK'), findsOneWidget);
      expect(find.text('Track B1'), findsOneWidget);
      final nextSong = find.ancestor(
        of: find.text('NEXT TRACK'),
        matching: find.byType(CueDisplay),
      );
      expect(
        find.descendant(of: nextSong, matching: find.text('Track B1')),
        findsOneWidget,
      );
      await tap(t, 'NEXT TRACK');
      expect(find.text('Play this track'), findsOneWidget);
      expect(music.current, 'A1');
      await tap(t, 'Track B1');
      expect(find.text('Play this track'), findsNothing);
      expect(find.text('NEXT CUE'), findsNothing);
      await tap(t, 'Pause');
    },
  );
  testWidgets(
    'player and queue survive all phone sizes, cutouts and rotation',
    (t) async {
      await launch(t, empty: true);
      await tap(t, 'Try sample class');
      addTearDown(t.view.resetPadding);
      addTearDown(t.view.resetViewPadding);
      for (final size in [
        const Size(320, 568),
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
        for (final rotated in [false, true]) {
          final padding = size.width <= 375
              ? const FakeViewPadding(top: 20)
              : rotated
              ? const FakeViewPadding(left: 59, right: 59, bottom: 21)
              : const FakeViewPadding(top: 59, bottom: 34);
          t.view.physicalSize = rotated ? size.flipped : size;
          t.view.padding = padding;
          t.view.viewPadding = padding;
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: '$size rotated $rotated');
          expect(
            find.text('Play').hitTestable(),
            findsOneWidget,
            reason: '$size rotated $rotated',
          );
          await tap(t, 'Workout');
          expect(find.text('Back to Live'), findsOneWidget);
          await tap(t, 'Back to Live');
        }
      }
    },
  );
  testWidgets('ending from the mini player returns to the unsaved draft', (
    t,
  ) async {
    final music = await launch(t);
    music.seconds = 6;
    await openPlayerFromHome(t);
    await tap(t, 'Play');
    await t.tap(find.byType(BackButton).first);
    await t.pumpAndSettle();
    await tap(t, 'Create Class');
    await t.enterText(find.byType(TextField).first, 'Keep my draft');
    await t.pumpAndSettle();
    await tap(t, 'OK');
    await tap(t, 'Live · Track A1');
    await t.tap(find.byTooltip('End class'));
    await t.pumpAndSettle();
    await tap(t, 'End class');
    expect(find.text('Keep my draft'), findsOneWidget);
    expect(find.byTooltip('Resume live class'), findsNothing);
    expect(music.playing, false);
  });

  testWidgets('a tap on the playing timeline cannot accidentally seek', (
    t,
  ) async {
    final music = await launch(t);
    music.seconds = 5;
    await openPlayerFromHome(t);
    await tap(t, 'Play');
    await t.tap(find.byType(Slider));
    await t.pumpAndSettle();
    expect(music.calls, ['load A1', 'play']);
    await t.drag(find.byType(Slider), const Offset(45, 0));
    await t.pumpAndSettle();
    expect(music.calls.last, startsWith('seek '));
    await tap(t, 'Pause');
    await t.tap(find.byType(Slider));
    await t.pumpAndSettle();
    expect(music.calls.last, startsWith('seek '));
  });

  testWidgets(
    'browse survives a live track change and reattaches to the correct song',
    (t) async {
      final music = await launch(t);
      music.seconds = 5;
      await openPlayerFromHome(t);
      await tap(t, 'Play');
      await tap(t, 'Post');
      music.ended = true;
      await t.pump(const Duration(milliseconds: 500));
      await t.pumpAndSettle();
      expect(music.current, 'B1');
      expect(find.text('Track C1'), findsOneWidget);
      await tap(t, 'Back to Live');
      expect(find.text('Track B1'), findsOneWidget);
      expect(music.calls, ['load A1', 'play', 'stop', 'load B1', 'play']);
      await tap(t, 'Pause');
    },
  );
  testWidgets(
    'background preference applies immediately to an active session',
    (t) async {
      final music = await launch(t);
      music.seconds = 6;
      await openPlayerFromHome(t);
      await tap(t, 'Play');
      await t.tap(find.byType(BackButton).first);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await tap(t, 'Playback');
      await tap(t, 'Continue in background');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pumpAndSettle();
      expect(music.playing, false);
      expect(music.awake, false);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('Paused · Track A1'), findsOneWidget);
      expect(music.calls, ['load A1', 'play', 'pause']);
    },
  );
}
