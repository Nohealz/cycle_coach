import 'dart:async';
import 'package:cycle_coach/app.dart';
import 'package:cycle_coach/features/backup/class_files.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'fixtures.dart';
import 'widget_helpers.dart';

const _music = MethodChannel('cycle_coach/apple_music');
const _copies = [
  {
    'id': 'clean-id',
    'rating': 'Clean',
    'album': 'SOUR',
    'playable': true,
    'seconds': 177.8,
    'added': 1650000000.0,
  },
  {
    'id': 'explicit-id',
    'rating': 'Explicit',
    'album': 'SOUR',
    'playable': true,
    'seconds': 178.2,
  },
  {
    'id': 'offline-id',
    'rating': 'Unrated',
    'album': 'SOUR',
    'playable': false,
    'seconds': 178.0,
  },
];

const _rows = [
  {'id': 'first', 'title': 'First song', 'artist': 'Test', 'seconds': 115.0},
  {
    'id': 'B1',
    'title': 'good 4 u',
    'artist': 'Olivia Rodrigo',
    'album': 'SOUR',
    'seconds': 178.0,
  },
  {'id': 'last', 'title': 'Last song', 'artist': 'Test', 'seconds': 161.0},
];

class _Library {
  final checks = <String>[];
  bool unavailable = false;
  Completer<void>? waiting;
  final calls = <String>[];
  bool reject = false;
  List? loaded;
  Future<Object?> handle(MethodCall call) async {
    calls.add(call.method);
    switch (call.method) {
      case 'authorize':
      case 'status':
        return 'authorized';
      case 'browse':
        return {
          'tracks': call.arguments['playlist'] == 'list-A'
              ? [
                  for (final row in _copies.take(2)) {..._rows[1], ...row},
                ]
              : _rows,
          'playlists': [
            {'id': 'list-A', 'name': 'My ride'},
          ],
          'more': false,
        };
      case 'pick':
        return {
          'tracks': call.arguments['single'] == true ? [_rows[1]] : _rows,
          'skipped': 0,
        };
      case 'available':
        checks.add(call.arguments['librarySongId'] ?? call.arguments['id']);
        if (waiting != null) await waiting!.future;
        final id = call.arguments['id'];
        if (id == 'clean-id' || id == 'explicit-id') {
          expect(call.arguments['librarySongId'], id);
          expect(call.arguments['libraryPlaylistId'], 'list-A');
          return true;
        }
        if (id != 'B1') return true;
        if (unavailable) {
          throw PlatformException(
            code: 'no_match',
            details: {'summary': 'No matching copies.'},
          );
        }
        // A song that disappeared between browsing and adding must not
        // silently switch to the copy with identical metadata.
        if (call.arguments['librarySongId'] == null ||
            call.arguments['librarySongId'] == 'B1') {
          throw PlatformException(
            code: call.arguments['librarySongId'] == null
                ? 'ambiguous'
                : 'selection_missing',
            details: {
              'summary': 'Direct lookup failed. Three matching recordings.',
              'copies': _copies,
            },
          );
        }
        if (reject) throw PlatformException(code: 'unplayable');
        return call.arguments['librarySongId'] == 'clean-id';
      case 'loadQueue':
        loaded = call.arguments['tracks'];
        return null;
      case 'position':
        return {
          'seconds': 5,
          'playing': true,
          'ended': false,
          'occurrence': 'A1',
        };
      case 'artwork':
      case 'play':
      case 'stop':
      case 'awake':
        return null;
      default:
        fail('Unexpected music command ${call.method}');
    }
  }
}

Future<_Library> _open(
  WidgetTester t, {
  Size size = const Size(390, 844),
  bool edit = false,
  String? firstRating,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  final lib = _Library();
  final messenger = t.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_music, lib.handle);
  addTearDown(() => messenger.setMockMethodCallHandler(_music, null));
  SharedPreferences.setMockInitialValues({
    PreferenceStore.key: acceptedSettings(edit ? '{"preflight":false}' : null),
  });
  final song = track('B1').song.copyWith(
    title: 'good 4 u',
    artist: 'Olivia Rodrigo',
    album: 'SOUR',
    duration: const Duration(seconds: 178),
  );
  var plan = ride('1').replaceEntry(Entry(song, [cue], 'Sprints'));
  if (firstRating != null) {
    final first = plan.entries.first;
    plan = plan.replaceEntry(
      Entry(first.song, first.cues, first.theme, null, firstRating),
    );
  }
  await LocalStorageService().save([plan]);
  await t.pumpWidget(const ProviderScope(child: App()));
  await t.pumpAndSettle();
  await tap(t, 'Classes');
  await tap(t, edit ? 'Edit' : 'Play');
  return lib;
}

void main() {
  useTestFonts();

  testWidgets(
    'MusicKit playlist keeps the chosen versions in tap order without asking again',
    (t) async {
      final lib = await _open(t, edit: true);
      await tap(t, 'Add Song');
      await tap(t, 'Playlists');
      await tap(t, 'My ride');
      expect(find.text('good 4 u'), findsNWidgets(2));
      await tap(t, 'Explicit · SOUR');
      await tap(t, 'Clean · SOUR');
      await tap(t, 'Add (2)');
      expect(find.text('Choose a copy'), findsNothing);
      expect(lib.checks, ['explicit-id', 'clean-id']);
      expect(find.text('Olivia Rodrigo · Clean'), findsOneWidget);
      expect(find.text('Olivia Rodrigo · Explicit'), findsOneWidget);
      expect(lib.calls, isNot(contains('play')));
      await tap(t, 'Save');
      final saved = (await LocalStorageService().load()).single;
      final pre = saved.sections[PlaylistKind.pre]!;
      expect(pre.map((e) => e.librarySongId), ['explicit-id', 'clean-id']);
      expect(pre.map((e) => e.recording?.rating), ['Explicit', 'Clean']);
      expect(pre.every((e) => e.recording?.playlistId == 'list-A'), isTrue);
      expect(pre.first.song.id, isNot(pre.last.song.id));
      final exported = exportPlans([saved]);
      for (final value in [
        'list-A',
        'explicit-id',
        'clean-id',
        'libraryRating',
        'libraryPlaylistId',
      ]) {
        expect(exported, isNot(contains(value)));
      }
      await tap(t, 'Open player');
      await tap(t, 'Play');
      final rows = lib.loaded!;
      expect(rows.take(2).map((e) => e['librarySongId']), [
        'explicit-id',
        'clean-id',
      ]);
      expect(
        rows.take(2).every((e) => e['libraryPlaylistId'] == 'list-A'),
        isTrue,
      );
      expect(find.text('Choose a copy'), findsNothing);
      await t.tap(find.byTooltip('End class'));
      await t.pumpAndSettle();
      await tap(t, 'End class');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'Add asks for a new copy if a selected recording disappeared before verification',
    (t) async {
      final lib = await _open(t, edit: true);
      await tap(t, 'Add Song');
      await tap(t, 'First song');
      await tap(t, 'good 4 u');
      await tap(t, 'Last song');
      await tap(t, 'Add (3)');
      expect(find.text('Choose a copy'), findsOneWidget);
      expect(lib.checks, ['first', 'B1']);
      expect((await LocalStorageService().load()).single.entries.length, 3);
      await tap(t, 'Copy 1 · Clean');
      await tap(t, 'Use this copy');
      expect(lib.checks, ['first', 'B1', 'clean-id', 'last']);
      await tap(t, 'Save');
      final pre = (await LocalStorageService().load())
          .single
          .sections[PlaylistKind.pre]!;
      expect(pre.map((e) => e.song.appleMusicId), ['first', 'B1', 'last']);
      expect(pre.map((e) => e.librarySongId), ['first', 'clean-id', 'last']);
      expect(lib.calls, isNot(contains('play')));
      expect(lib.loaded, isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'native picker checks every selection and can skip just the unavailable song',
    (t) async {
      final lib = await _open(t, edit: true, size: const Size(320, 568));
      lib.unavailable = true;
      await tap(t, 'Add Song');
      await tap(t, 'Open iPhone music picker');
      await tap(t, 'Add (3)');
      expect(find.text('Song not added'), findsOneWidget);
      await tap(t, 'Cancel');
      expect(find.text('Add (3)'), findsOneWidget);
      await tap(t, 'Add (3)');
      await tap(t, 'Retry');
      await tap(t, 'Skip song');
      expect(lib.checks, ['first', 'B1', 'first', 'B1', 'B1', 'last']);
      await tap(t, 'Save');
      final pre = (await LocalStorageService().load())
          .single
          .sections[PlaylistKind.pre]!;
      expect(pre.map((e) => e.song.appleMusicId), ['first', 'last']);
      expect(lib.loaded, isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'changing an imported rating requires an explicit confirmation',
    (t) async {
      await _open(t, edit: true, firstRating: 'Explicit');
      Future<void> chooseClean() async {
        await t.tap(find.byTooltip('Track options').first);
        await t.pumpAndSettle();
        await tap(t, 'Replace track');
        await tap(t, 'Open iPhone music picker');
        await tap(t, 'Copy 1 · Clean');
        await tap(t, 'Use this copy');
        expect(find.text('Change recording rating?'), findsOneWidget);
      }

      await chooseClean();
      await tap(t, 'Cancel');
      expect(find.text('1. Track A1'), findsOneWidget);
      expect(find.text('Test · Explicit'), findsOneWidget);
      await chooseClean();
      await tap(t, 'Use Clean version');
      await tap(t, 'Save');
      final saved = (await LocalStorageService().load()).single.entries.first;
      expect(saved.rating, 'Clean');
      expect(saved.librarySongId, 'clean-id');
      expect(saved.cues.single.title, 'Climb');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'Replace track checks the Apple picker choice and keeps the original placement and cues',
    (t) async {
      final lib = await _open(t, edit: true);
      await t.tap(find.byTooltip('Track options').first);
      await t.pumpAndSettle();
      await tap(t, 'Replace track');
      await tap(t, 'good 4 u');
      expect(find.text('Skip song'), findsNothing);
      await tap(t, 'Cancel');
      await tap(t, 'Open iPhone music picker');
      await tap(t, 'Copy 1 · Clean');
      await tap(t, 'Use this copy');
      await tap(t, 'Save');
      final replacement =
          (await LocalStorageService().load()).single.entries.first;
      expect(replacement.song.id, 'A1');
      expect(replacement.song.appleMusicId, 'B1');
      expect(replacement.librarySongId, 'clean-id');
      expect(replacement.cues.single.title, 'Climb');
      expect(lib.checks, ['B1', 'B1', 'clean-id']);
      expect(lib.loaded, isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'cancel a slow selection check without popping the picker when MusicKit replies',
    (t) async {
      final lib = await _open(t, edit: true);
      lib.waiting = Completer<void>();
      await tap(t, 'Add Song');
      await tap(t, 'First song');
      await t.tap(find.text('Add (1)'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Checking song'), findsOneWidget);
      await tap(t, 'Cancel');
      lib.waiting!.complete();
      await t.pumpAndSettle();
      expect(find.text('Add (1)'), findsOneWidget);
      expect((await LocalStorageService().load()).single.entries.length, 3);
      expect(lib.checks, ['first']);
      expect(t.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'choose one verified library copy, keep cues and reuse the choice after reopening',
    (t) async {
      final lib = await _open(t);
      expect(find.textContaining('Multiple copies'), findsWidgets);
      await tap(t, 'Review');
      expect(find.text('Choose a copy'), findsOneWidget);
      await tap(t, 'Copy 3 · Unrated');
      expect(find.byIcon(Icons.check_circle), findsNothing);
      await tap(t, 'Copy 1 · Clean');
      await tap(t, 'Use this copy');
      expect(find.textContaining('Multiple copies'), findsNothing);
      expect(lib.calls, isNot(contains('play')));
      expect(lib.loaded, isNull);
      final saved = (await LocalStorageService().load()).single;
      final fixed = saved.entries.elementAt(1);
      expect(fixed.librarySongId, 'clean-id');
      expect(fixed.recording?.rating, 'Clean');
      expect(fixed.song.appleMusicId, 'B1');
      expect(fixed.theme, 'Sprints');
      expect(fixed.cues.single.title, 'Climb');
      expect(
        fixed.withTheme('New').withCues([]).duplicate().librarySongId,
        'clean-id',
      );
      expect(exportPlans([saved]), isNot(contains('clean-id')));
      await t.tap(find.byTooltip('End class'));
      await t.pumpAndSettle();
      await tap(t, 'End class');
      await tap(t, 'Play');
      expect(find.text('Review'), findsNothing);
      await tap(t, 'Play');
      expect(lib.loaded![1]['librarySongId'], 'clean-id');
      expect(lib.loaded![1]['occurrence'], 'B1');
      expect(lib.loaded![0].containsKey('librarySongId'), isFalse);
      await t.tap(find.byTooltip('End class'));
      await t.pumpAndSettle();
      await tap(t, 'End class');
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'cancel and failed verification leave the original unchanged, diagnostics are private',
    (t) async {
      final lib = await _open(t, size: const Size(320, 568));
      final original = encodeLibrary(await LocalStorageService().load());
      await t.dragUntilVisible(
        find.text('Choose copy'),
        find.byKey(const ValueKey('timeline')),
        const Offset(0, -150),
      );
      await t.pumpAndSettle();
      await tap(t, 'Choose copy');
      await tap(t, 'Cancel');
      expect(encodeLibrary(await LocalStorageService().load()), original);
      await t.tap(find.byTooltip('Check class'));
      await t.pumpAndSettle();
      await tap(t, 'good 4 u');
      String? copied;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tap(t, 'Copy details');
      expect(copied, contains('ambiguous'));
      expect(copied, contains('Three matching recordings'));
      for (final private in [
        'good 4 u',
        'Olivia Rodrigo',
        'clean-id',
        'B1',
        'Sprints',
        'SOUR',
      ]) {
        expect(copied, isNot(contains(private)));
      }
      lib.reject = true;
      await tap(t, 'Copy 1 · Clean');
      await tap(t, 'Use this copy');
      expect(encodeLibrary(await LocalStorageService().load()), original);
      expect(lib.loaded, isNull);
      expect(lib.calls, isNot(contains('play')));
      expect(find.textContaining('Choose another copy'), findsOneWidget);
      await tap(t, 'Review');
      expect(find.textContaining('Explicit'), findsOneWidget);
      expect(find.textContaining('Clean'), findsNothing);
      await tap(t, 'Cancel');
      expect(t.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'Classes can cancel or confirm ending live playback without deleting the class',
    (t) async {
      final music = await launch(t, size: const Size(390, 844));
      music.seconds = 5;
      await tap(t, 'Classes');
      await tap(t, 'Play');
      await tap(t, 'Play');
      await t.pageBack();
      await t.pumpAndSettle();
      final button = find.text('End class');
      expect(
        t.getCenter(button).dx,
        greaterThan(t.getCenter(find.text('Back to Live')).dx),
      );
      expect(DefaultTextStyle.of(t.element(button)).style.color, stopRed);
      await tap(t, 'End class');
      await tap(t, 'Cancel');
      expect(music.playing, isTrue);
      await tap(t, 'End class');
      await t.tap(find.text('End class').last);
      await t.pumpAndSettle();
      expect(music.playing, isFalse);
      expect(find.text('Back to Live'), findsNothing);
      expect(find.text('Edit'), findsNWidgets(2));
      expect((await LocalStorageService().load()).length, 2);
    },
  );

  testWidgets(
    'Classes respects the lock and confirmation preference on small phones',
    (t) async {
      await launch(
        t,
        prefs: '{"confirmEnd":false}',
        size: const Size(320, 568),
      );
      await tap(t, 'Classes');
      await tap(t, 'Play');
      await t.tap(find.byTooltip('Lock controls'));
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'End class');
      expect(find.text('Back to Live'), findsOneWidget);
      await tap(t, 'Back to Live');
      await t.tap(find.byTooltip('Unlock controls'));
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'End class');
      expect(find.text('End class?'), findsNothing);
      expect(find.text('Back to Live'), findsNothing);
    },
  );
}
