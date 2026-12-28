import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/features/classes/domain/sample_ride.dart';
import 'package:cycle_coach/features/class_player/presentation/cue_display.dart';
import 'package:cycle_coach/features/class_player/presentation/queue_browser.dart';
import 'package:cycle_coach/features/create_class/presentation/song_theme.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fixtures.dart';
import 'widget_helpers.dart';

Future<FakeMusic> start(
  WidgetTester t, {
  List<Ride>? rides,
  String? prefs,
  Size size = const Size(390, 844),
}) async {
  final music = await launch(t, rides: rides, prefs: prefs, size: size);
  music.seconds = 5;
  await openPlayerFromHome(t);
  await tap(t, 'Play');
  await t.pump(const Duration(milliseconds: 300));
  await t.pumpAndSettle();
  return music;
}

Future<void> sample(
  WidgetTester t,
  FakeMusic music,
  int second, {
  bool ended = false,
}) async {
  music.seconds = second;
  music.ended = ended;
  await t.pump(const Duration(milliseconds: 300));
  await t.pumpAndSettle();
}

Ride plan({int count = 2, bool pre = false}) {
  final r = ride('1');
  return Ride(
    id: r.id,
    name: r.name,
    createdAt: r.createdAt,
    updatedAt: r.updatedAt,
    sections: {
      if (pre) PlaylistKind.pre: [track('Intro')],
      PlaylistKind.workout: [for (int i = 0; i < count; i++) track('W$i')],
      PlaylistKind.post: [track('End')],
    },
  );
}

void main() {
  useTestFonts();
  testWidgets(
    'a long earlier cue list reveals its heading and returns without seeking',
    (t) async {
      final r = plan(count: 4);
      final first = r.entries.first
          .withCues([
            for (int i = 0; i < 18; ++i)
              CueCard(
                id: 'past$i',
                title: 'Effort $i',
                offset: Duration(seconds: i * 12),
              ),
          ])
          .withTheme('Flat road');
      final music = await start(
        t,
        rides: [r.replaceEntry(first)],
        size: const Size(375, 667),
      );
      await t.tap(find.byTooltip('Next track'));
      await t.pumpAndSettle();
      final calls = [...music.calls];
      final list = find.byKey(const ValueKey('timeline'));
      final controller = t.widget<CustomScrollView>(list).controller!;
      await tap(t, '1 earlier song');
      await tap(t, 'Flat road');
      expect(find.text('Flat road').hitTestable(), findsOneWidget);
      expect(find.text('Effort 0').hitTestable(), findsOneWidget);
      expect(find.text('Effort 17').hitTestable(), findsNothing);
      expect(
        controller.offset,
        lessThan(-controller.position.viewportDimension),
      );
      await tap(t, 'Back to Live');
      expect(controller.offset, 0);
      expect(find.text('Effort 0'), findsNothing);
      expect(music.calls, calls);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'history honors reduced motion and disabled auto-return across track changes',
    (t) async {
      final r = plan(count: 4);
      final music = await start(
        t,
        rides: [r.replaceEntry(r.entries.first.withCues([]))],
        prefs:
            '{"autoReturn":false,"reduce":true,"playerSize":1.25,"cueSize":1.4}',
        size: const Size(320, 568),
      );
      await t.tap(find.byTooltip('Next track'));
      await t.pumpAndSettle();
      await tap(t, '1 earlier song');
      final earlier = find.byKey(const ValueKey('earlier-0'));
      expect(
        find.descendant(of: earlier, matching: find.byIcon(Icons.expand_more)),
        findsNothing,
      );
      await tap(t, 'Track W0');
      final list = find.byKey(const ValueKey('timeline'));
      final controller = t.widget<CustomScrollView>(list).controller!;
      final before = controller.offset;
      await sample(t, music, 35);
      expect(controller.offset, before);
      expect(find.text('Back to Live').hitTestable(), findsOneWidget);
      await sample(t, music, 235);
      expect(controller.offset, before);
      await sample(t, music, 240, ended: true);
      await sample(t, music, 15);
      expect(music.current, 'W2');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('current-song')),
          matching: find.text('Track W2'),
        ),
        findsOneWidget,
      );
      expect(find.text('Back to Live').hitTestable(), findsOneWidget);
      await t.tap(find.text('Back to Live'));
      await t.pump();
      expect(controller.offset, 0);
      await t.pumpAndSettle();
      expect(find.text('2 earlier songs'), findsOneWidget);
      expect(t.takeException(), isNull);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'a song warning waits for a history drag to finish and only returns once',
    (t) async {
      final music = await start(
        t,
        rides: [plan(count: 6)],
        prefs: '{"pulse":false}',
      );
      await t.tap(find.byTooltip('Next track'));
      await t.pumpAndSettle();
      await sample(t, music, 228);
      final calls = [...music.calls];
      final list = find.byKey(const ValueKey('timeline'));
      final controller = t.widget<CustomScrollView>(list).controller!;
      final finger = await t.startGesture(t.getCenter(list));
      await finger.moveBy(const Offset(0, 25));
      await finger.moveBy(const Offset(0, 70));
      await t.pumpAndSettle();
      expect(controller.offset, isNegative);
      await sample(t, music, 230);
      expect(controller.offset, isNegative);
      await finger.up();
      await t.pumpAndSettle();
      expect(controller.offset, 0);
      await tap(t, '1 earlier song');
      await sample(t, music, 231);
      expect(controller.offset, isNegative);
      await tap(t, 'Back to Live');
      expect(music.calls, calls);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'earlier placements open read-only while both live cues and the song stay pinned',
    (t) async {
      final r = plan(count: 5);
      final music = await start(
        t,
        rides: [
          r
              .replaceEntry(
                r.entries.first.withCues([
                  const CueCard(
                    id: 'a',
                    title: 'First climb',
                    offset: Duration.zero,
                  ),
                  const CueCard(
                    id: 'b',
                    title: 'Last sprint',
                    offset: Duration(seconds: 20),
                  ),
                ]),
              )
              .replaceEntry(
                r.entries.elementAt(2).withCues([
                  const CueCard(
                    id: 'c',
                    title: 'Ride seated',
                    offset: Duration.zero,
                  ),
                  cue,
                ]),
              ),
        ],
      );
      for (var i = 0; i < 2; i++) {
        await t.tap(find.byTooltip('Next track'));
        await t.pumpAndSettle();
      }
      await sample(t, music, 10);
      final calls = [...music.calls];
      final timeline = find.byKey(const ValueKey('timeline'));
      final controller = t.widget<CustomScrollView>(timeline).controller!;
      final cueTop = t.getTopLeft(find.text('Ride seated'));
      final dock = find.byKey(const ValueKey('current-song'));
      final songTop = t.getTopLeft(dock);
      expect(controller.offset, 0);
      expect(find.text('Track W0').hitTestable(), findsNothing);
      expect(find.text('First climb'), findsNothing);
      await tap(t, '2 earlier songs');
      expect(controller.offset, isNegative);
      expect(find.text('Track W0').hitTestable(), findsOneWidget);
      expect(find.text('First climb'), findsNothing);
      await tap(t, 'Track W0');
      expect(find.text('First climb').hitTestable(), findsOneWidget);
      expect(find.text('Last sprint').hitTestable(), findsOneWidget);
      await tap(t, 'Last sprint');
      expect(find.text('Play this track'), findsNothing);
      expect(find.byTooltip('Edit song'), findsNothing);
      expect(t.getTopLeft(find.text('Ride seated')), cueTop);
      expect(t.getTopLeft(dock), songTop);
      expect(
        find.descendant(of: dock, matching: find.text('Track W2')),
        findsOneWidget,
      );
      await tap(t, 'Track W1');
      expect(find.text('Last sprint'), findsNothing);
      expect(find.text('Climb').hitTestable(), findsNWidgets(2));
      await tap(t, 'Track W1');
      expect(find.text('Climb').hitTestable(), findsOneWidget);
      await tap(t, 'Back to Live');
      expect(controller.offset, 0);
      expect(find.text('Track W1').hitTestable(), findsNothing);
      expect(music.calls, calls);
      expect(music.playing, isTrue);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'scrolling back across sections reveals collapsed history and returns at ten seconds',
    (t) async {
      final music = await start(t, rides: [plan(pre: true)]);
      await tap(t, 'Start Workout');
      await sample(t, music, 20);
      final list = find.byKey(const ValueKey('timeline'));
      final controller = t.widget<CustomScrollView>(list).controller!;
      final calls = [...music.calls];
      await t.drag(list, const Offset(0, 220));
      await t.pumpAndSettle();
      expect(find.text('PRE-WORKOUT').hitTestable(), findsOneWidget);
      expect(find.text('Track Intro').hitTestable(), findsOneWidget);
      expect(find.text('Back to Live'), findsOneWidget);
      await tap(t, 'Track Intro');
      await sample(t, music, 34);
      expect(controller.offset, isNegative);
      expect(find.text('Climb').hitTestable(), findsNWidgets(2));
      music.seconds = 35;
      await t.pump(const Duration(milliseconds: 300));
      final before = controller.offset;
      await t.pump(const Duration(milliseconds: 300));
      expect(controller.offset, inExclusiveRange(before, 0));
      await t.pumpAndSettle();
      expect(controller.offset, 0);
      expect(find.text('Back to Live'), findsNothing);
      expect(find.text('Climb'), findsOneWidget);
      expect(music.calls, calls);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'The pre-start cue form uses the section of the song being edited',
    (t) async {
      await launch(t, rides: [plan(count: 1, pre: true)]);
      await openPlayerFromHome(t);
      await tap(t, 'Mark cue');
      expect(
        Theme.of(
          t.element(find.byKey(const ValueKey('cue-time-slider'))),
        ).colorScheme.primary,
        const Color(0xff87caff),
      );
      await tap(t, 'Cancel');
    },
  );
  testWidgets('opening cue can be edited and removed from NOW before play', (
    t,
  ) async {
    final base = plan(count: 1);
    final first = base.entries.first.withCues([
      cue.copyWith(offset: Duration.zero),
    ]);
    await launch(t, rides: [base.replaceEntry(first)]);
    await openPlayerFromHome(t);
    await tap(t, 'Climb');
    expect(find.text('Edit cue'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'Stand');
    await tap(t, 'Save');
    expect(
      (await LocalStorageService().load())
          .single
          .entries
          .first
          .cues
          .single
          .title,
      'Stand',
    );
    await t.tap(find.byTooltip('Cue options').first);
    await t.pumpAndSettle();
    await tap(t, 'Delete cue');
    await tap(t, 'Delete');
    expect(
      (await LocalStorageService().load()).single.entries.first.cues,
      isEmpty,
    );
  });
  test(
    'legacy classes and themed duplicates round trip without changing library metadata',
    () {
      final r = ride('1');
      expect(encodeLibrary([r]), isNot(contains('"theme"')));
      final first = decodeLibrary(encodeLibrary([r])).single.entries.first;
      expect(first.displayTitle, 'Track A1');
      expect(first.displaySubtitle, 'Test');
      final changed = first.withTheme('   Mountain   ').withCues([cue]);
      final themed = r.replaceEntry(changed);
      final restored = decodeLibrary(
        encodeLibrary([themed.duplicate('Copy')]),
      ).single;
      final copy = restored.entries.first;
      expect(copy.displayTitle, 'Mountain');
      expect(copy.displaySubtitle, 'Track A1 · Test');
      expect(copy.song.appleMusicId, first.song.appleMusicId);
      expect(copy.song.id, isNot(first.song.id));
      expect(copy.withTheme(' ').displayTitle, 'Track A1');
      expect(copy.withTheme('Sprint').displayTitle, 'Sprint');
      expect(first.theme, isEmpty);
      expect(changed.theme, 'Mountain');
    },
  );

  testWidgets(
    'new tracks have a blank theme and reuse their saved theme after a draft edit',
    (t) async {
      await launch(t, empty: true);
      await tap(t, 'Create Class');
      await t.enterText(find.byType(TextField).first, 'Tuesday');
      await tap(t, 'Add Song');
      await tap(t, 'Connect');
      await tap(t, 'Track A');
      await tap(t, 'Add (1)');
      final field = find
          .descendant(
            of: find.byType(SongThemeField),
            matching: find.byType(TextField),
          )
          .first;
      expect(t.widget<TextField>(field).controller!.text, '');
      await t.enterText(field, 'Hill repeats');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await tap(t, 'Save');
      await tap(t, 'Classes');
      await tap(t, 'Edit');
      expect(t.widget<TextField>(field).controller!.text, 'Hill repeats');
      await t.tap(find.byTooltip('Track options').first);
      await t.pumpAndSettle();
      await tap(t, 'Copy song');
      await tap(t, 'Paste Song');
      await tap(t, 'Save');
      final saved = (await LocalStorageService().load()).single;
      expect(saved.entries.map((e) => e.theme), [
        'Hill repeats',
        'Hill repeats',
      ]);
    },
  );

  testWidgets(
    'preview stays open without a timeout and returns once per ten-second crossing',
    (t) async {
      final music = await start(t);
      await tap(t, 'Post');
      await t.pump(const Duration(minutes: 2));
      await t.pumpAndSettle();
      expect(find.text('Back to Live'), findsOneWidget);
      await sample(t, music, 34);
      expect(find.text('Back to Live'), findsOneWidget);
      await sample(t, music, 35);
      expect(find.text('Back to Live'), findsNothing);
      await tap(t, 'Post');
      await sample(t, music, 37);
      expect(find.text('Back to Live'), findsOneWidget);
      await sample(t, music, 229);
      expect(find.text('Back to Live'), findsOneWidget);
      // The ten-second song warning pulses continuously until the transition.
      music.seconds = 230;
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 800));
      expect(find.text('Back to Live'), findsNothing);
      expect(music.calls, ['load A1', 'play']);
      await tap(t, 'Pause');
    },
  );

  for (final prefs in ['{"returnDelay":0}', '{"autoReturn":false}']) {
    testWidgets('disabled return is honored with $prefs', (t) async {
      final music = await start(t, prefs: prefs);
      await tap(t, 'Post');
      await sample(t, music, 35);
      music.seconds = 230;
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 900));
      expect(find.text('NEXT TRACK'), findsOneWidget);
      expect(find.text('Back to Live'), findsOneWidget);
      await tap(t, 'Pause');
    });
  }

  testWidgets(
    'editing stays hidden after Play, including pause, section previews and rejoin',
    (t) async {
      final music = await launch(t);
      music.seconds = 5;
      await openPlayerFromHome(t);
      void expectReadOnly() {
        for (final label in ['Edit song', 'Edit song theme', 'Cue options']) {
          expect(find.byTooltip(label), findsNothing);
        }
        for (final label in [
          'Mark cue',
          'Add cue',
          'Edit theme',
          'Edit cue',
          'Delete cue',
        ]) {
          expect(find.text(label), findsNothing);
        }
      }

      expect(find.text('Mark cue'), findsOneWidget);
      expect(find.byTooltip('Edit song theme'), findsOneWidget);
      await tap(t, 'Play');
      expectReadOnly();
      await tap(t, 'Post');
      expectReadOnly();
      await tap(t, 'Climb');
      expect(find.byType(TextField), findsNothing);
      expect(music.calls, ['load A1', 'play']);
      await tap(t, 'Pause');
      expectReadOnly();
      await tap(t, 'Back to Live');
      expectReadOnly();
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'Classes');
      await tap(t, 'Back to Live');
      expectReadOnly();
      await t.tap(find.byTooltip('End class'));
      await t.pumpAndSettle();
      await tap(t, 'End class');
      await tap(t, 'Play');
      expect(find.byTooltip('Edit song theme'), findsOneWidget);
      expect(find.text('Mark cue'), findsOneWidget);
    },
  );

  testWidgets(
    'a cue-free song stays closed and can still be prepared or played',
    (t) async {
      final r = ride('1');
      final empty = r
          .replaceEntry(r.entries.first.withCues([]))
          .replaceEntry(r.entries.elementAt(1).withCues([]));
      final music = await launch(t, rides: [empty], size: const Size(320, 568));
      music.seconds = 5;
      await openPlayerFromHome(t);
      final first = find.byType(TimelineTrack).first;
      expect(find.text('UPCOMING CUES'), findsNothing);
      expect(
        find.descendant(of: first, matching: find.byIcon(Icons.expand_more)),
        findsNothing,
      );
      await t.tap(
        find.descendant(
          of: find.byKey(const ValueKey('current-song')),
          matching: find.byTooltip('Edit song'),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, 'Mark cue');
      await t.enterText(find.byType(TextField).first, 'Easy spin');
      await t.enterText(find.byType(TextField).last, '00:30');
      await tap(t, 'Save');
      expect(find.text('UPCOMING CUES'), findsOneWidget);
      await tap(t, 'Play');
      await sample(t, music, 30);
      expect(find.text('UPCOMING CUES'), findsNothing);
      expect(find.byTooltip('Edit song'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('current-song')),
          matching: find.byIcon(Icons.expand_more),
        ),
        findsNothing,
      );
      expect(find.textContaining('0 cues'), findsNothing);
      await tap(t, 'Workout');
      final song = find.descendant(
        of: find.byKey(const ValueKey('timeline')),
        matching: find.text('Track B1'),
      );
      await t.scrollUntilVisible(
        song,
        65,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('timeline')),
              matching: find.byType(Scrollable),
            )
            .first,
        maxScrolls: 6,
      );
      await t.pumpAndSettle();
      await t.tap(song);
      await t.pumpAndSettle();
      expect(find.text('Play this track'), findsNothing);
      expect(find.byIcon(Icons.expand_more), findsNothing);
      expect(music.current, 'A1');
      await t.tap(
        find.descendant(
          of: find.byKey(const ValueKey('timeline')),
          matching: find.byTooltip('Play this track'),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, 'Cancel');
      expect(music.current, 'A1');
      await t.tap(
        find.descendant(
          of: find.byKey(const ValueKey('timeline')),
          matching: find.byTooltip('Play this track'),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, 'Play now');
      expect(music.current, 'B1');
      expect(find.text('UPCOMING CUES'), findsNothing);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'only one song opens in a section and tapping it again closes it',
    (t) async {
      final music = await start(t);
      await tap(t, 'Workout');
      expect(find.byKey(const ValueKey('cue-A1-cue')), findsOneWidget);
      await tap(t, 'Track B1');
      expect(find.byTooltip('Cue options'), findsNothing);
      expect(find.byKey(const ValueKey('cue-B1-cue')), findsOneWidget);
      expect(find.byKey(const ValueKey('cue-A1-cue')), findsNothing);
      await tap(t, 'Track A1');
      expect(find.byTooltip('Cue options'), findsNothing);
      expect(find.byKey(const ValueKey('cue-A1-cue')), findsOneWidget);
      await tap(t, 'Track A1');
      expect(find.byKey(const ValueKey('cue-A1-cue')), findsNothing);
      expect(music.calls, ['load A1', 'play']);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'the dock identifies a cue-free workout even after a failed song check',
    (t) async {
      final r = plan(count: 1);
      final workout = r.entries.first.withCues([]).withTheme('Sprints');
      final music = await launch(t, rides: [r.replaceEntry(workout)]);
      music.granted = true;
      music.unavailable.add('W0');
      await tap(t, 'Classes');
      await tap(t, 'Play');
      void checkOrder() {
        expect(find.text('NOW'), findsNothing);
        expect(find.text('NEXT CUE'), findsNothing);
        expect(find.text('Sprints'), findsOneWidget);
        expect(find.text('NEXT SECTION'), findsOneWidget);
        expect(find.text('Track End'), findsOneWidget);
        expect(
          t.getBottomLeft(find.text('Sprints')).dy,
          lessThan(t.getTopLeft(find.byType(Slider)).dy),
        );
      }

      checkOrder();
      expect(find.textContaining('Couldn’t verify this song'), findsWidgets);
      music.unavailable.clear();
      await tap(t, 'Play');
      checkOrder();
      await tap(t, 'Post');
      expect(
        find.descendant(
          of: find.byType(CueDisplay),
          matching: find.text('NEXT SECTION'),
        ),
        findsOneWidget,
      );
      await tap(t, 'Back to Live');
      checkOrder();
      expect(music.calls, ['load W0', 'play']);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'cue-free next song is one actionable row, even for a repeated recording',
    (t) async {
      final r = plan(pre: true);
      final pre = r.entries.first.withCues([]);
      final first = r.entries.elementAt(1).withCues([]);
      final copy = Entry(first.song.copyWith(id: 'W1'), [], 'Second pass');
      final music = await start(
        t,
        rides: [r.replaceEntry(pre).replaceEntry(first).replaceEntry(copy)],
      );
      expect(find.text('Pre-workout repeats'), findsOneWidget);
      expect(find.text('Track Intro'), findsOneWidget);
      expect(find.text('NEXT TRACK'), findsNothing);
      await t.tap(find.byTooltip('Next track'));
      await t.pumpAndSettle();
      expect(find.text('Track W0'), findsOneWidget);
      expect(find.text('Second pass'), findsOneWidget);
      final next = find.ancestor(
        of: find.text('NEXT TRACK'),
        matching: find.byType(CueDisplay),
      );
      expect(
        find.descendant(of: next, matching: find.byIcon(Icons.expand_more)),
        findsNothing,
      );
      await t.tap(
        find.descendant(of: next, matching: find.byTooltip('Play this track')),
      );
      await t.pumpAndSettle();
      expect(find.text('Change the live song?'), findsOneWidget);
      await tap(t, 'Cancel');
      expect(music.playing, isTrue);
      await tap(t, 'Pause');
    },
  );

  testWidgets('unavailable songs appear inline across pre, workout and post', (
    t,
  ) async {
    final music = await launch(t, rides: [plan(pre: true)]);
    music.granted = true;
    music.seconds = 5;
    music.unavailable.addAll(['Intro', 'End']);
    await tap(t, 'Classes');
    await tap(t, 'Play');
    expect(music.requests, 0);
    expect(music.checked, ['Intro', 'W0', 'W1', 'End']);
    expect(music.calls, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('2 songs need attention'), findsOneWidget);
    await tap(t, 'Post');
    expect(
      find.text('Couldn’t verify this song. Tap Check class to retry.'),
      findsOneWidget,
    );
    await tap(t, 'Back to Live');
    music.unavailable.clear();
    await tap(t, 'Play');
    expect(find.textContaining('need attention'), findsNothing);
    expect(music.current, 'Intro');
    await tap(t, 'Pause');
  });

  testWidgets(
    'pre repeat marker keeps every section reachable and confirms before saving',
    (t) async {
      final music = await start(t, rides: [plan(pre: true)]);
      expect(find.text('Pre-workout repeats'), findsOneWidget);
      await t.drag(
        find.byKey(const ValueKey('timeline')),
        const Offset(0, -500),
      );
      await t.pumpAndSettle();
      expect(find.text('Track W0'), findsOneWidget);
      expect(find.text('Track End'), findsOneWidget);
      await tap(t, 'Pre');
      await tap(t, 'Pre-workout repeats');
      expect(find.text('Turn off pre-workout repeat?'), findsOneWidget);
      await tap(t, 'Cancel');
      await tap(t, 'Pre-workout repeats');
      await tap(t, 'Turn off');
      expect(find.text('Pre-workout repeats'), findsNothing);
      expect(music.calls, ['load Intro', 'play']);
      final store = PreferenceStore();
      addTearDown(store.dispose);
      await store.ready;
      expect(store.current.get(Pref.loopPre), isFalse);
      await tap(t, 'Back to Live');
      await sample(t, music, 240, ended: true);
      expect(find.text('Continue'), findsOneWidget);
      await tap(t, 'Continue');
      expect(music.current, 'W0');
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'post repeat follows the last cue and can be turned off in place',
    (t) async {
      final music = await start(
        t,
        rides: [plan(count: 1)],
        size: const Size(320, 568),
      );
      await sample(t, music, 240, ended: true);
      expect(music.current, 'End');
      await sample(t, music, 80);
      expect(find.text('REPEAT'), findsOneWidget);
      expect(find.text('FINISH'), findsNothing);
      await sample(t, music, 240, ended: true);
      expect(music.current, 'End');
      expect(music.playing, isTrue);
      await sample(t, music, 80);
      final before = [...music.calls];
      await tap(t, 'Post-workout repeats');
      expect(find.text('Turn off post-workout repeat?'), findsOneWidget);
      await tap(t, 'Cancel');
      await tap(t, 'Post-workout repeats');
      await tap(t, 'Turn off');
      expect(music.calls, before);
      expect(find.text('Post-workout repeats'), findsNothing);
      expect(find.text('FINISH'), findsOneWidget);
      final store = PreferenceStore();
      addTearDown(store.dispose);
      await store.ready;
      expect(store.current.get(Pref.loopPost), isFalse);
      expect(store.current.get(Pref.loopPre), isTrue);
      await sample(t, music, 240, ended: true);
      expect(music.playing, isFalse);
    },
  );

  testWidgets('auto advance into workout suppresses the repeat marker', (
    t,
  ) async {
    final music = await start(
      t,
      rides: [plan(pre: true)],
      prefs: '{"startWorkout":true}',
    );
    expect(find.text('Pre-workout repeats'), findsNothing);
    await sample(t, music, 240, ended: true);
    expect(music.current, 'W0');
    expect(find.text('Start Workout'), findsNothing);
    await tap(t, 'Pause');
  });

  testWidgets('Classes opens paused and Start Workout follows live playback', (
    t,
  ) async {
    final music = await launch(t, rides: [plan(pre: true)]);
    music.seconds = 5;
    music.granted = true;
    await tap(t, 'Classes');
    await tap(t, 'Play');
    bool enabled() =>
        t
            .widget<FilledButton>(
              find.ancestor(
                of: find.text('Start Workout'),
                matching: find.byWidgetPredicate((w) => w is FilledButton),
              ),
            )
            .onPressed !=
        null;
    expect(music.checked, ['Intro', 'W0', 'W1', 'End']);
    expect(music.calls, isEmpty);
    expect(enabled(), isFalse);
    await tap(t, 'Play');
    expect(music.calls, ['load Intro', 'play']);
    expect(enabled(), isTrue);
    await tap(t, 'Pause');
    final calls = [...music.calls];
    await t.tap(find.byType(BackButton).first);
    await t.pumpAndSettle();
    await tap(t, 'Back to Live');
    expect(music.calls, calls);
    expect(music.playing, isFalse);
    expect(enabled(), isFalse);
    await tap(t, 'Play');
    await tap(t, 'Start Workout');
    expect(find.text('Start Workout'), findsNothing);
    expect(find.text('Start Cooldown'), findsNothing);
    expect(music.current, 'W0');
    expect(music.playing, isTrue);
    await tap(t, 'Pause');
  });

  testWidgets(
    'live rows fold progressively and previews replace the live disclosure',
    (t) async {
      final r = ride('1');
      final first = r.entries.first.withCues([
        cue,
        const CueCard(
          id: 'second',
          title: 'Sprint',
          offset: Duration(seconds: 60),
        ),
      ]);
      final music = await start(t, rides: [r.replaceEntry(first)]);
      final row = find.byWidgetPredicate((w) => w is TimelineTrack && w.lead);
      final open = t.getSize(row).height;
      await t.tap(find.text('Track A1'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 150));
      final midway = t.getSize(row).height;
      await t.pumpAndSettle();
      final closed = row.evaluate().isEmpty ? 0.0 : t.getSize(row).height;
      expect(midway, inExclusiveRange(closed, open));
      expect(find.text('UPCOMING CUES'), findsNothing);
      expect(find.text('NOW'), findsNothing);
      expect(find.text('NEXT CUE'), findsOneWidget);
      await tap(t, 'Track A1');
      await tap(t, 'Track B1');
      expect(find.text('UPCOMING CUES'), findsNothing);
      expect(find.byKey(const ValueKey('cue-B1-cue')), findsOneWidget);
      await tap(t, 'Track B1');
      expect(find.byKey(const ValueKey('cue-B1-cue')), findsNothing);
      await tap(t, 'Track B1');
      await tap(t, 'Back to Live');
      expect(find.byKey(const ValueKey('cue-A1-second')), findsOneWidget);
      expect(find.text('Play this track'), findsNothing);
      expect(music.calls, ['load A1', 'play']);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'Mark cue snapshots the current second and the slider only edits the draft',
    (t) async {
      final music = await launch(t);
      await openPlayerFromHome(t);
      final player = t
          .widget<TimelineTrack>(find.byType(TimelineTrack).first)
          .p;
      await player.seek(const Duration(seconds: 17));
      await t.pumpAndSettle();
      await tap(t, 'Mark cue');
      final slider = find.byKey(const ValueKey('cue-time-slider'));
      final field = find.byType(TextField).last;
      String timestamp() => t.widget<TextField>(field).controller!.text;
      expect(timestamp(), '00:17');
      expect(t.widget<Slider>(slider).value, 17);
      expect(t.widget<Slider>(slider).divisions, 239);
      expect(player.position.inSeconds, 17);
      await t.enterText(find.byType(TextField).first, 'Out of the saddle');
      await t.enterText(field, '01:15');
      await t.pumpAndSettle();
      expect(t.widget<Slider>(slider).value, 75);
      await t.enterText(field, '00:45');
      await tap(t, 'Save');
      expect(find.text('A cue already starts at this time.'), findsOneWidget);
      await t.enterText(field, '04:00');
      await tap(t, 'Save');
      expect(find.text('Use mm:ss within the track.'), findsOneWidget);
      await t.ensureVisible(slider);
      await t.pumpAndSettle();
      await t.drag(slider, const Offset(300, 0));
      await t.pumpAndSettle();
      expect(timestamp(), '03:59');
      expect(t.widget<Slider>(slider).value, 239);
      await tap(t, 'Save');
      final first = (await LocalStorageService().load()).first.entries.first;
      expect(first.cues.last.offset.inSeconds, 239);
      expect(player.position.inSeconds, 17);
      expect(music.calls, isEmpty);
      await tap(t, 'Workout');
      await tap(t, 'Out of the saddle');
      expect(t.widget<Slider>(slider).value, 239);
      await tap(t, 'Cancel');
    },
  );

  testWidgets(
    'the dock keeps the current song while the next track opens into Now',
    (t) async {
      final r = ride('1');
      final first = r.entries.first.withTheme('Cadence push');
      final second = r.entries
          .elementAt(1)
          .withTheme('Rolling hills')
          .withCues([
            const CueCard(
              id: 'cue',
              title: 'Start the climb',
              offset: Duration.zero,
            ),
            const CueCard(
              id: 'later',
              title: 'Add resistance',
              offset: Duration(minutes: 1),
            ),
          ]);
      final music = await start(
        t,
        rides: [r.replaceEntry(first).replaceEntry(second)],
      );
      await sample(t, music, 100);
      final cards = find.byType(CueDisplay);
      for (final text in ['Rolling hills', 'Climb', 'Start the climb']) {
        expect(find.text(text), findsOneWidget);
        expect(
          find.descendant(of: cards, matching: find.text(text)),
          findsOneWidget,
        );
      }
      expect(
        t.getTopLeft(find.text('Climb')).dy,
        lessThan(t.getTopLeft(find.text('Cadence push')).dy),
      );
      expect(
        t.getTopLeft(find.text('Cadence push')).dy,
        greaterThan(t.getBottomLeft(find.text('NEXT TRACK')).dy),
      );
      expect(
        find.descendant(of: cards, matching: find.text('02:20')),
        findsOneWidget,
      );
      await tap(t, 'Rolling hills');
      expect(find.text('Start the climb'), findsOneWidget);
      expect(find.text('Add resistance'), findsOneWidget);
      expect(find.text('Play this track'), findsOneWidget);
      expect(music.calls, ['load A1', 'play']);
      await tap(t, 'Start the climb');
      expect(find.text('Play this track'), findsNothing);
      final opening = find.text('Start the climb');
      final original = t.element(opening);
      final before = t.getTopLeft(opening).dy;
      await sample(t, music, 229);
      Color? fill() {
        final card = find
            .ancestor(of: opening, matching: find.byType(Container))
            .first;
        return (t.widget<Container>(card).decoration! as BoxDecoration).color;
      }

      final normal = fill();
      music.seconds = 230;
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 320));
      final bright = fill();
      expect(bright, isNot(normal));
      await t.pump(const Duration(milliseconds: 550));
      expect(
        fill(),
        isNot(bright),
        reason: 'the track and cue pulse together at ten seconds',
      );
      expect(
        find.descendant(of: cards, matching: find.text('00:10')),
        findsOneWidget,
      );
      // The provider reports the end of A, then B begins at zero.
      music.seconds = 0;
      music.ended = true;
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 370));
      final middle = t.getTopLeft(opening).dy;
      await t.pumpAndSettle();
      expect(t.element(opening), same(original));
      expect(middle, inExclusiveRange(t.getTopLeft(opening).dy, before));
      expect(find.text('Climb'), findsNothing);
      expect(find.text('NEXT TRACK'), findsNothing);
      expect(find.text('NEXT CUE'), findsOneWidget);
      expect(find.text('Add resistance'), findsOneWidget);
      expect(music.current, 'B1');
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'a later first cue shows its offset separately from the song countdown',
    (t) async {
      final r = plan(count: 1);
      final end = r.entries.last.withCues([
        const CueCard(
          id: 'end',
          title: 'Easy spin',
          offset: Duration(seconds: 25),
        ),
      ]);
      final music = await start(
        t,
        rides: [r.replaceEntry(end)],
        prefs:
            '{"loopPost":false,"reduce":true,"playerSize":1.25,"cueSize":1.4,"countUp":true}',
        size: const Size(320, 568),
      );
      await sample(t, music, 231);
      final cards = find.byType(CueDisplay);
      for (final text in [
        'NEXT SECTION',
        'Easy spin',
        'First cue at 00:25',
        '00:09',
        'POST-WORKOUT',
      ]) {
        expect(
          find.descendant(of: cards, matching: find.text(text)),
          findsOneWidget,
        );
      }
      expect(t.takeException(), isNull);
      await sample(t, music, 0, ended: true);
      await sample(t, music, 5);
      expect(find.text('NOW'), findsNothing);
      expect(find.text('First cue at 00:25'), findsNothing);
      expect(find.text('Easy spin'), findsOneWidget);
      expect(find.text('NEXT CUE'), findsOneWidget);
      expect(find.text('Elapsed'), findsOneWidget);
      await sample(t, music, 25);
      expect(find.text('NOW'), findsOneWidget);
      expect(find.text('FINISH'), findsOneWidget);
      expect(find.text('NEXT TRACK'), findsNothing);
      await tap(t, 'Pause');
    },
  );

  testWidgets('manual starts do not promise an automatic first cue', (t) async {
    final music = await start(
      t,
      rides: [plan(count: 1)],
      prefs: '{"startPost":false}',
    );
    await sample(t, music, 234);
    expect(find.text('Manual start'), findsOneWidget);
    expect(find.text('First cue at 00:45'), findsNothing);
    await sample(t, music, 240, ended: true);
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('NOW'), findsNothing);
    expect(music.current, isNull);
  });

  testWidgets(
    'disabling the next track keeps the compact Now and the ordinary queue',
    (t) async {
      final music = await start(t, prefs: '{"nextTrack":false}');
      await sample(t, music, 235);
      expect(find.text('NEXT TRACK'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('current-song')),
          matching: find.text('Track A1'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(TimelineTrack),
          matching: find.text('Track B1'),
        ),
        findsOneWidget,
      );
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'pre-workout repeat previews the returning track, never the workout',
    (t) async {
      final r = plan(pre: true);
      final intro = r.entries.first.withCues([
        const CueCard(id: 'a', title: 'Loosen up', offset: Duration.zero),
        const CueCard(
          id: 'b',
          title: 'Spin faster',
          offset: Duration(seconds: 20),
        ),
      ]);
      final music = await start(
        t,
        rides: [r.replaceEntry(intro)],
        prefs: '{"pulse":false}',
      );
      await sample(t, music, 234);
      expect(find.text('REPEAT'), findsOneWidget);
      expect(find.text('Loosen up'), findsOneWidget);
      expect(find.text('Track Intro'), findsOneWidget);
      expect(find.text('Spin faster'), findsOneWidget);
      expect(find.text('Pre-workout repeats'), findsOneWidget);
      expect(find.text('NEXT SECTION'), findsNothing);
      await tap(t, 'Pre-workout repeats');
      await tap(t, 'Turn off');
      expect(find.text('REPEAT'), findsNothing);
      expect(find.text('Loosen up'), findsNothing);
      expect(find.text('Manual start'), findsOneWidget);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'the dock changes songs while the former cue fades without accepting taps',
    (t) async {
      final r = plan(count: 5);
      final tracks = r.entries.toList();
      final music = await start(
        t,
        rides: [
          r
              .replaceEntry(tracks[0].withCues([]))
              .replaceEntry(tracks[1].withCues([])),
        ],
      );
      final dock = find.byKey(const ValueKey('current-song'));
      final dockTop = t.getTopLeft(dock);
      expect(
        find.descendant(of: dock, matching: find.text('Track W0')),
        findsOneWidget,
      );
      await t.tap(find.byTooltip('Next track'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 140));
      expect(music.current, 'W1');
      expect(
        find.descendant(of: dock, matching: find.text('Track W1')),
        findsOneWidget,
      );
      expect(find.text('Track W0').hitTestable(), findsNothing);
      expect(t.getTopLeft(dock), dockTop);
      await t.pumpAndSettle();
      expect(find.text('Track W0').hitTestable(), findsNothing);
      expect(find.text('Track W1'), findsOneWidget);
      expect(find.text('NEXT TRACK'), findsOneWidget);
      for (final action in ['Previous track', 'Next track', 'Previous track']) {
        await t.tap(find.byTooltip(action));
        await t.pump();
        await t.pump(const Duration(milliseconds: 140));
      }
      await t.pumpAndSettle();
      expect(music.current, 'W0');
      expect(find.text('Track W0'), findsOneWidget);
      expect(find.text('Track W1'), findsOneWidget);
      expect(find.text('NEXT TRACK'), findsOneWidget);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'the upcoming cue rises into Now and stays readable during promotion',
    (t) async {
      final r = ride('1');
      final cues = sampleRide().entries.first.cues;
      final music = await start(
        t,
        rides: [r.replaceEntry(r.entries.first.withCues(cues))],
      );
      music.seconds = 19;
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 450));
      final next = find.text('Relax your shoulders');
      final before = t.getTopLeft(next).dy;
      final initialHeight = t.getSize(next).height;
      music.seconds = 20;
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 350));
      expect(next, findsOneWidget);
      final midway = t.getTopLeft(next).dy;
      final midwayHeight = t.getSize(next).height;
      await t.pump(const Duration(milliseconds: 190));
      final lateHeight = t.getSize(next).height;
      await t.pumpAndSettle();
      expect(
        lateHeight,
        inInclusiveRange(midwayHeight, t.getSize(next).height),
      );
      expect(next, findsOneWidget);
      expect(midway, inExclusiveRange(t.getTopLeft(next).dy, before));
      expect(
        midwayHeight,
        inExclusiveRange(initialHeight, t.getSize(next).height),
      );
      expect(find.text('Find your rhythm'), findsNothing);
      expect(find.text('Add a little resistance'), findsOneWidget);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'Now enters with the first cue and disappears before it on seek',
    (t) async {
      final music = await start(t);
      expect(find.text('NOW'), findsNothing);
      final top = t.getTopLeft(find.text('NEXT CUE')).dy;
      final title = find.text('Climb').first;
      final small = t.getSize(title).height;
      music.seconds = 45;
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 350));
      expect(title, findsOneWidget);
      final growing = t.getSize(title).height;
      await t.pumpAndSettle();
      expect(growing, inExclusiveRange(small, t.getSize(title).height));
      expect(find.text('NOW'), findsOneWidget);
      await sample(t, music, 7);
      expect(find.text('NOW'), findsNothing);
      expect(t.getTopLeft(find.text('NEXT CUE')).dy, top);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'timers follow the live section while browsing, cooling down and replaying',
    (t) async {
      final music = await start(t, rides: [plan(pre: true)]);
      expect(find.text('Pre elapsed'), findsOneWidget);
      expect(find.text('Workout ends'), findsOneWidget);
      await tap(t, 'Workout');
      expect(find.text('Pre elapsed'), findsOneWidget);
      await tap(t, 'Start Workout');
      await sample(t, music, 5);
      expect(find.text('Workout elapsed'), findsOneWidget);
      expect(find.text('07:55'), findsOneWidget);
      expect(find.text('Start Cooldown'), findsNothing);
      await tap(t, 'Post');
      await tap(t, 'Play this track');
      await tap(t, 'Play now');
      expect(find.text('Post elapsed'), findsOneWidget);
      expect(find.text('Workout ended'), findsOneWidget);
      await t.tap(find.byTooltip('Previous track'));
      await t.pumpAndSettle();
      expect(find.text('Workout elapsed'), findsOneWidget);
      expect(find.text('Workout ends'), findsOneWidget);
      await tap(t, 'Pause');
    },
  );

  testWidgets('rapid section switches and reversal never interrupt playback', (
    t,
  ) async {
    final music = await start(t, rides: [plan(pre: true)]);
    for (final label in [
      'Post',
      'Workout',
      'Pre',
      'Back to Live',
      'Workout',
      'Back to Live',
    ]) {
      await t.tap(find.text(label).hitTestable().first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 145));
      expect(t.takeException(), isNull);
    }
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('timeline')), findsOneWidget);
    expect(find.text('NEXT CUE'), findsOneWidget);
    expect(find.text('Climb'), findsOneWidget);
    expect(find.text('UPCOMING CUES'), findsNothing);
    expect(music.calls, ['load Intro', 'play']);
    await tap(t, 'Pause');
  });

  testWidgets(
    'first workout and cooldown songs can be started directly after confirmation',
    (t) async {
      final music = await start(t, rides: [plan(pre: true)]);
      for (final (kind, id) in [
        ('Workout', 'W0'),
        ('Post', 'End'),
        ('Pre', 'Intro'),
      ]) {
        final previous = music.current;
        await tap(t, kind);
        if (kind == 'Pre') {
          expect(find.text('Play this track'), findsNothing);
          await tap(t, 'Track Intro');
        }
        await tap(t, 'Play this track');
        await tap(t, 'Cancel');
        expect(music.current, previous);
        await tap(t, 'Play this track');
        await tap(t, 'Play now');
        expect(music.current, id);
        expect(music.playing, true);
      }
      await tap(t, 'Pause');
    },
  );
  testWidgets(
    'pre-start themes persist independently of cue edits without starting audio',
    (t) async {
      final music = await launch(t);
      await openPlayerFromHome(t);
      await t.tap(find.byTooltip('Edit song theme'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'Climbing');
      await tap(t, 'Save');
      expect(find.text('Climbing'), findsOneWidget);
      expect(find.text('Track A1 · Test'), findsOneWidget);
      await tap(t, 'Workout');
      await tap(t, 'Climb');
      await t.enterText(find.byType(TextField).first, 'Seated');
      await tap(t, 'Save');
      final saved = (await LocalStorageService().load()).first.entries.first;
      expect(saved.theme, 'Climbing');
      expect(saved.cues.single.title, 'Seated');
      expect(music.calls, isEmpty);
    },
  );

  testWidgets(
    'live list only shows later cues, and seeking back restores them',
    (t) async {
      final r = ride('1');
      final first = r.entries.first.withCues([
        cue,
        const CueCard(
          id: 'second',
          title: 'Sprint',
          offset: Duration(seconds: 60),
        ),
      ]);
      final music = await start(t, rides: [r.replaceEntry(first)]);
      final past = find.byKey(const ValueKey('cue-A1-cue'));
      final later = find.byKey(const ValueKey('cue-A1-second'));
      expect(past, findsNothing);
      expect(find.text('Climb'), findsOneWidget);
      expect(later, findsOneWidget);
      expect(find.text('Track A1'), findsOneWidget);
      expect(
        t.getTopLeft(later).dy,
        lessThan(t.getTopLeft(find.text('Track A1')).dy),
      );
      await sample(t, music, 45);
      expect(past, findsNothing);
      expect(later, findsNothing);
      expect(find.text('UPCOMING CUES'), findsNothing);
      expect(find.text('Sprint'), findsOneWidget);
      await tap(t, 'Workout');
      expect(past, findsNothing);
      expect(later, findsOneWidget);
      await tap(t, 'Back to Live');
      expect(
        t.getTopLeft(find.text('NEXT CUE')).dy,
        lessThan(t.getTopLeft(find.text('Track A1')).dy),
      );
      await sample(t, music, 60);
      expect(
        t.getTopLeft(find.text('NOW')).dy,
        lessThan(t.getTopLeft(find.text('Track A1')).dy),
      );
      expect(
        t.getBottomLeft(find.text('Track A1')).dy,
        lessThan(t.getTopLeft(find.byType(Slider)).dy),
      );
      expect(find.byKey(const ValueKey('cue-A1-second')), findsNothing);
      expect(find.text('UPCOMING CUES'), findsNothing);
      await tap(t, 'Track A1');
      expect(find.text('UPCOMING CUES'), findsNothing);
      await tap(t, 'Workout');
      expect(past, findsNothing);
      expect(find.byKey(const ValueKey('cue-A1-second')), findsNothing);
      await tap(t, 'Back to Live');
      await sample(t, music, 10);
      expect(find.text('NEXT TRACK'), findsNothing);
      expect(find.text('NEXT CUE'), findsOneWidget);
      expect(past, findsNothing);
      expect(later, findsOneWidget);
      expect(find.text('Climb'), findsOneWidget);
      await sample(t, music, 240, ended: true);
      await sample(t, music, 10);
      expect(find.text('Track A1').hitTestable(), findsNothing);
      expect(find.text('Track B1'), findsOneWidget);
      expect(find.text('POST-WORKOUT'), findsOneWidget);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'a long timeline builds visible rows on demand and preserves browsing until return',
    (t) async {
      final music = await start(t, rides: [plan(count: 120)]);
      final list = find.byKey(const ValueKey('timeline'));
      final controller = t.widget<CustomScrollView>(list).controller!;
      expect(find.byType(TimelineTrack).evaluate().length, lessThan(15));
      expect(find.text('Track W119'), findsNothing);
      await t.drag(list, const Offset(0, -340));
      await t.pumpAndSettle();
      expect(find.text('Back to Live'), findsOneWidget);
      expect(
        t.getBottomLeft(find.text('Back to Live')).dy,
        lessThan(t.getTopLeft(find.byType(Slider)).dy),
      );
      final offset = controller.offset;
      await sample(t, music, 15);
      expect(controller.offset, offset);
      await sample(t, music, 35);
      expect(find.text('Back to Live'), findsNothing);
      expect(controller.offset, 0);
      await t.drag(list, const Offset(0, -105));
      await t.pumpAndSettle();
      await tap(t, 'Track W3');
      expect(find.text('Play this track'), findsOneWidget);
      await tap(t, 'Back to Live');
      expect(find.text('Play this track'), findsNothing);
      expect(controller.offset, 0);
      expect(music.calls, ['load W0', 'play']);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'reduce motion disables the pulse and keeps the ten-second warning visible',
    (t) async {
      final music = await start(
        t,
        prefs: '{"reduce":true,"playerSize":1.25,"cueSize":1.4}',
        size: const Size(320, 568),
      );
      await sample(t, music, 42);
      expect(find.text('NEXT CUE'), findsOneWidget);
      final card = find
          .ancestor(of: find.text('NEXT CUE'), matching: find.byType(Container))
          .first;
      expect(
        ((t.widget<Container>(card).foregroundDecoration! as BoxDecoration)
                    .border!
                as Border)
            .top
            .color,
        Colors.transparent,
      );
      await tap(t, 'Post');
      expect(find.text('Back to Live').hitTestable(), findsOneWidget);
      await tap(t, 'Back to Live');
      await tap(t, 'Pause');
    },
  );
  test('themed sample is personal data even with the original class name', () {
    final original = sampleRide();
    final entry = original.entries.first.withTheme('Intervals');
    final custom = original.replaceEntry(entry);
    expect(isSampleRide(original), true);
    expect(isSampleRide(custom), false);
    expect(isSampleRide(decodeLibrary(encodeLibrary([custom])).single), false);
  });

  testWidgets('automatic return waits until the scroll gesture finishes', (
    t,
  ) async {
    final music = await start(t, rides: [plan(count: 25)]);
    final list = find.byKey(const ValueKey('timeline'));
    final finger = await t.startGesture(t.getCenter(list));
    // The live header now also recognizes taps. Move past the gesture
    // threshold, then keep dragging with the finger down.
    await finger.moveBy(const Offset(0, -24));
    await finger.moveBy(const Offset(0, -146));
    await t.pumpAndSettle();
    expect(
      find.text('Back to Live'),
      findsOneWidget,
      reason: 'Drag opened browsing',
    );
    expect(
      t
          .widget<CustomScrollView>(list)
          .controller!
          .position
          .isScrollingNotifier
          .value,
      isTrue,
      reason: 'Drag is still active',
    );
    await sample(t, music, 35);
    expect(find.text('Back to Live'), findsOneWidget);
    await finger.up();
    await t.pumpAndSettle();
    expect(find.text('Back to Live'), findsNothing);
    expect(music.calls, ['load W0', 'play']);
    await tap(t, 'Pause');
  });

  testWidgets(
    'switching away from a long cue list keeps the tapped song in view',
    (t) async {
      final ride = plan(count: 18);
      final first = ride.entries.first.withCues([
        for (int i = 1; i <= 20; i++)
          CueCard(
            id: 'c$i',
            title: 'Interval $i',
            offset: Duration(seconds: 20 + 10 * i),
          ),
      ]);
      final music = await start(t, rides: [ride.replaceEntry(first)]);
      await tap(t, 'Workout');
      final next = find.text('Track W1');
      final list = find.byKey(const ValueKey('timeline'));
      await t.dragUntilVisible(next, list, const Offset(0, -200));
      await t.pumpAndSettle();
      await tap(t, 'Track W1');
      expect(next.hitTestable(), findsOneWidget);
      expect(find.text('Play this track').hitTestable(), findsOneWidget);
      expect(music.calls, ['load W0', 'play']);
      await tap(t, 'Pause');
    },
  );

  testWidgets('a section waits for a drag to finish before returning live', (
    t,
  ) async {
    final music = await start(t, rides: [plan(count: 25)]);
    await tap(t, 'Workout');
    final list = find.byKey(const ValueKey('timeline'));
    final finger = await t.startGesture(t.getCenter(list));
    await finger.moveBy(const Offset(0, -30));
    await finger.moveBy(const Offset(0, -180));
    await t.pumpAndSettle();
    await sample(t, music, 35);
    expect(find.text('Back to Live'), findsOneWidget);
    await finger.up();
    await t.pumpAndSettle();
    expect(find.text('Back to Live'), findsNothing);
    expect(music.calls, ['load W0', 'play']);
    await tap(t, 'Pause');
  });

  testWidgets('a changing next-song card keeps the preview scroll position', (
    t,
  ) async {
    final r = plan(count: 25);
    final music = await start(
      t,
      rides: [r.replaceEntry(r.entries.first.withCues([]))],
      prefs: '{"autoReturn":false}',
    );
    final list = find.byKey(const ValueKey('timeline'));
    await t.drag(list, const Offset(0, -240));
    await t.pumpAndSettle();
    final before = t.getTopLeft(find.text('Track W5'));
    await sample(t, music, 240, ended: true);
    await sample(t, music, 10);
    expect(music.current, 'W1');
    expect(t.getTopLeft(find.text('Track W5')), before);
    await tap(t, 'Back to Live');
    expect(find.text('NEXT CUE'), findsOneWidget);
    expect(find.text('NEXT TRACK'), findsNothing);
    await tap(t, 'Pause');
  });

  testWidgets(
    'while reading ahead, a tall cue cannot shift the song under the finger',
    (t) async {
      final r = plan(count: 25);
      final first = r.entries.first.withCues([
        cue,
        const CueCard(
          id: 'later',
          title:
              'Settle into a long climb with relaxed shoulders and a steady pace',
          offset: Duration(seconds: 100),
        ),
      ]);
      final music = await start(
        t,
        rides: [r.replaceEntry(first)],
        prefs: '{"autoReturn":false}',
      );
      final list = find.byKey(const ValueKey('timeline'));
      await t.drag(list, const Offset(0, -300));
      await t.pumpAndSettle();
      final before = t.getTopLeft(find.text('Track W6'));
      await sample(t, music, 49);
      expect(t.getTopLeft(find.text('Track W6')), before);
      await tap(t, 'Back to Live');
      expect(find.byKey(const ValueKey('cue-W0-cue')), findsNothing);
      await tap(t, 'Pause');
    },
  );
}
