import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/features/classes/domain/sample_ride.dart';
import 'package:cycle_coach/features/class_player/presentation/queue_browser.dart';
import 'package:cycle_coach/features/create_class/presentation/song_theme.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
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
  await tap(t, 'Open player');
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
      await sample(t, music, 230);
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
      await sample(t, music, 230);
      expect(find.text('Back to Live'), findsOneWidget);
      await tap(t, 'Pause');
    });
  }

  testWidgets(
    'an open cue editor survives warnings and a track change, then saves to the original song',
    (t) async {
      final music = await start(t);
      await tap(t, 'Workout');
      await tap(t, 'Climb');
      await t.enterText(find.byType(TextField).first, 'Push harder');
      await sample(t, music, 35);
      await sample(t, music, 230);
      await sample(t, music, 240, ended: true);
      await sample(t, music, 12);
      expect(find.text('Push harder'), findsOneWidget);
      expect(find.text('Live · Track B1'), findsOneWidget);
      await tap(t, 'Save');
      expect(find.text('Back to Live'), findsNothing);
      expect(music.current, 'B1');
      expect(music.playing, true);
      final saved = (await LocalStorageService().load()).first;
      expect(saved.entries.first.cues.single.title, 'Push harder');
      expect(saved.entries.elementAt(1).cues.single.title, 'Climb');
      await tap(t, 'Post');
      await tap(t, 'Climb');
      await tap(t, 'Cancel');
      expect(find.text('Back to Live'), findsNothing);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'expanded songs are independent and the current song can be collapsed',
    (t) async {
      final music = await start(t);
      await tap(t, 'Workout');
      expect(find.byTooltip('Cue options'), findsOneWidget);
      await tap(t, 'Track B1');
      expect(find.byTooltip('Cue options'), findsNWidgets(2));
      await tap(t, 'Track A1');
      expect(find.byTooltip('Cue options'), findsOneWidget);
      await tap(t, 'Track B1');
      expect(find.byTooltip('Cue options'), findsNothing);
      expect(music.calls, ['load A1', 'play']);
      await tap(t, 'Pause');
    },
  );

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
    'live themes persist independently of cue edits and never reload audio',
    (t) async {
      final music = await start(t);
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
      expect(music.calls, ['load A1', 'play']);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'consumed cues roll away, seeking restores them and history remains in the section browser',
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
      expect(past, findsOneWidget);
      await sample(t, music, 45);
      expect(past, findsNothing);
      expect(find.byKey(const ValueKey('cue-A1-second')), findsOneWidget);
      await sample(t, music, 61);
      expect(find.byKey(const ValueKey('cue-A1-second')), findsNothing);
      await tap(t, 'Workout');
      expect(past, findsOneWidget);
      await tap(t, 'Back to Live');
      await sample(t, music, 10);
      expect(past, findsOneWidget);
      await sample(t, music, 240, ended: true);
      await sample(t, music, 10);
      expect(find.text('Track A1'), findsNothing);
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
      final controller = t.widget<ListView>(list).controller!;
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
      await t.drag(list, const Offset(0, -280));
      await t.pumpAndSettle();
      await tap(t, 'Track W1');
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
          .ancestor(
            of: find.text('NEXT CUE'),
            matching: find.byType(AnimatedContainer),
          )
          .first;
      expect(
        (t.widget<AnimatedContainer>(card).decoration! as BoxDecoration)
            .boxShadow,
        isNull,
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
    await finger.moveBy(const Offset(0, -170));
    await t.pumpAndSettle();
    await sample(t, music, 35);
    expect(find.text('Back to Live'), findsOneWidget);
    await finger.up();
    await t.pumpAndSettle();
    expect(find.text('Back to Live'), findsNothing);
    expect(music.calls, ['load W0', 'play']);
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
      final before = t.getTopLeft(find.text('Track W1'));
      await sample(t, music, 49);
      expect(t.getTopLeft(find.text('Track W1')), before);
      await tap(t, 'Back to Live');
      expect(find.byKey(const ValueKey('cue-W0-cue')), findsNothing);
      await tap(t, 'Pause');
    },
  );
}
