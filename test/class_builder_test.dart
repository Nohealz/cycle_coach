import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/features/classes/domain/sample_ride.dart';
import 'package:cycle_coach/features/create_class/presentation/song_theme.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'package:cycle_coach/shared/theme/app_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';
import 'widget_helpers.dart';

Finder _section(PlaylistKind kind) => find.byKey(ValueKey(kind));

Finder _in(PlaylistKind kind, Finder child) =>
    find.descendant(of: _section(kind), matching: child);

void main() {
  useTestFonts();

  for (final reduce in [false, true]) {
    testWidgets(
      'a missing name returns to the top of a long draft (reduce motion $reduce)',
      (t) async {
        final original = sampleRide();
        await launch(
          t,
          rides: [original],
          size: const Size(320, 568),
          prefs: '{"reduce":$reduce}',
        );
        await tap(t, 'Classes');
        await tap(t, 'Edit');
        await t.enterText(find.byType(TextField).first, '   ');
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
        final list = find.byType(Scrollable).first;
        await t.scrollUntilVisible(
          find.text('Start Over'),
          300,
          scrollable: list,
        );
        await t.pumpAndSettle();
        final position = t.state<ScrollableState>(list).position;
        final start = position.pixels;
        expect(start, greaterThan(500));
        expect(find.text('Class name'), findsNothing);
        await t.tap(find.text('Save'));
        await t.pump();
        await t.pump(AppMotion.expand ~/ 2);
        expect(
          position.pixels,
          reduce ? equals(0) : inExclusiveRange(0, start),
        );
        await t.pumpAndSettle();
        expect(position.pixels, position.minScrollExtent);
        expect(find.text('Give this class a name.'), findsOneWidget);
        expect(find.text('Class name'), findsOneWidget);
        expect(
          t.widget<TextField>(find.byType(TextField).first).focusNode!.hasFocus,
          isTrue,
        );
        expect(t.testTextInput.isVisible, isTrue);
        expect((await LocalStorageService().load()).single.name, original.name);
        expect(find.text('Class saved'), findsNothing);

        await t.enterText(find.byType(TextField).first, 'New name');
        await tap(t, 'Save');
        expect(find.text('Give this class a name.'), findsNothing);
        await tap(t, 'Home');
        expect(find.byTooltip('Settings'), findsOneWidget);
        final saved = (await LocalStorageService().load()).single;
        expect(saved.name, 'New name');
        expect(
          saved.entries.map((e) => e.song.id),
          original.entries.map((e) => e.song.id),
        );
      },
    );
  }

  testWidgets('Home after saving opens the menu and retains the new class', (
    t,
  ) async {
    final music = await launch(t, empty: true, size: const Size(320, 568));
    await tap(t, 'Create Class');
    await t.enterText(find.byType(TextField).first, 'Friday morning');
    await tap(t, 'Add Song');
    await tap(t, 'Use silent demo tracks');
    await tap(t, 'Warm-up');
    await tap(t, 'Add (1)');
    await tap(t, 'Save');
    for (final label in ['Open player', 'Classes', 'Home']) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    await tap(t, 'Home');
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(find.text('Create Class'), findsOneWidget);
    expect(find.text('Class saved'), findsNothing);
    expect(find.text('Discard changes?'), findsNothing);
    expect(music.playing, isFalse);
    await tap(t, 'Classes');
    expect(find.text('Friday morning'), findsOneWidget);
    expect(
      (await LocalStorageService().load()).single.entries.single.song.title,
      'Warm-up',
    );
  });

  testWidgets(
    'sections fold independently and keep totals without dirtying the class',
    (t) async {
      await launch(t, rides: [sampleRide()]);
      await tap(t, 'Classes');
      await tap(t, 'Edit');
      final pre = _section(PlaylistKind.pre);
      final open = t.getSize(pre).height;
      await t.tap(find.text('Pre-Workout'));
      await t.pump();
      await t.pump(AppMotion.expand ~/ 2);
      final mid = t.getSize(pre).height;
      await t.pumpAndSettle();
      expect(mid, lessThan(open));
      expect(mid, greaterThan(t.getSize(pre).height));
      expect(find.text('1. Warm-up'), findsNothing);
      expect(find.text('1. Cadence push'), findsOneWidget);
      await tap(t, 'Workout');
      await tap(t, 'Post-Workout');
      expect(find.text('Add Song'), findsNothing);
      expect(find.byType(SongThemeField), findsNothing);
      expect(find.byType(Switch), findsNothing);
      for (final (kind, duration, songs, cues) in [
        (PlaylistKind.pre, '02:30', '1 song', '3 cues'),
        (PlaylistKind.workout, '07:30', '2 songs', '6 cues'),
        (PlaylistKind.post, '03:00', '1 song', '2 cues'),
      ]) {
        for (final label in [kind.title, duration, songs, cues]) {
          expect(_in(kind, find.text(label)).hitTestable(), findsOneWidget);
        }
      }
      await tap(t, 'Workout');
      expect(find.text('1. Cadence push'), findsOneWidget);
      expect(find.text('Add Song'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('Classes'), findsOneWidget);
    },
  );

  testWidgets(
    'a folded section saves its theme, song order, cues and shuffle setting',
    (t) async {
      final plan = sampleRide();
      await launch(t, rides: [plan]);
      await tap(t, 'Classes');
      await tap(t, 'Edit');
      const pre = PlaylistKind.pre;
      await t.tap(_in(pre, find.byType(Switch)));
      await t.pumpAndSettle();
      final theme = find.descendant(
        of: _in(pre, find.byType(SongThemeField)),
        matching: find.byType(TextField),
      );
      await t.enterText(theme, 'Start easy');
      await t.pumpAndSettle();
      await tap(t, pre.title);
      expect(t.testTextInput.isVisible, isFalse);
      expect(_in(pre, find.byIcon(Icons.shuffle_rounded)), findsOneWidget);
      await tap(t, pre.title);
      expect(t.widget<TextField>(theme).controller!.text, 'Start easy');
      expect(t.testTextInput.isVisible, isFalse);
      await tap(t, pre.title);
      await tap(t, 'Workout');
      await tap(t, 'Post-Workout');
      await tap(t, 'Save');
      final saved = (await LocalStorageService().load()).single;
      expect(saved.shufflePre, isTrue);
      expect(saved.entries.first.theme, 'Start easy');
      expect(
        saved.entries.map((e) => e.song.id),
        plan.entries.map((e) => e.song.id),
      );
      expect(
        saved.entries.expand((e) => e.cues).map((c) => c.id),
        plan.entries.expand((e) => e.cues).map((c) => c.id),
      );
    },
  );

  testWidgets(
    'adding a song only updates its section and respects reduced motion',
    (t) async {
      await launch(
        t,
        empty: true,
        size: const Size(320, 568),
        prefs: '{"reduce":true}',
      );
      await tap(t, 'Create Class');
      await t.tap(find.text('Pre-Workout'));
      await t.pump();
      expect(_in(PlaylistKind.pre, find.text('Add Song')), findsNothing);
      await tap(t, 'Post-Workout');
      await tap(t, 'Add Song');
      await tap(t, 'Use silent demo tracks');
      await tap(t, 'Warm-up');
      await tap(t, 'Add (1)');
      expect(find.text('1. Warm-up'), findsOneWidget);
      expect(find.text('Add Song'), findsOneWidget);
      await tap(t, 'Workout');
      expect(find.text('Add Song'), findsNothing);
      expect(_in(PlaylistKind.workout, find.text('1 song')), findsOneWidget);
      expect(_in(PlaylistKind.workout, find.text('02:30')), findsOneWidget);
      expect(find.text('0 songs'), findsNWidgets(2));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('dragging after reopening moves the warning with its song', (
    t,
  ) async {
    final plan = ride('1');
    final missing = plan.entries.first;
    await launch(
      t,
      rides: [
        plan.replaceEntry(
          Entry(missing.song.copyWith(appleMusicId: null), missing.cues),
        ),
      ],
    );
    await tap(t, 'Classes');
    await tap(t, 'Edit');
    await tap(t, 'Pre-Workout');
    await tap(t, 'Workout');
    expect(
      _in(PlaylistKind.workout, find.byIcon(Icons.warning_amber_rounded)),
      findsOneWidget,
    );
    await tap(t, 'Workout');
    final handles = _in(PlaylistKind.workout, find.byIcon(Icons.drag_handle));
    final delta = t.getCenter(handles.last) - t.getCenter(handles.first);
    await t.timedDrag(
      handles.first,
      delta + const Offset(0, 30),
      const Duration(milliseconds: 500),
    );
    await t.pumpAndSettle();
    expect(find.text('1. Track B1'), findsOneWidget);
    expect(find.text('2. Track A1'), findsOneWidget);
    expect(_in(PlaylistKind.pre, find.text('Add Song')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('A1')),
        matching: find.text('Relink this track to your library'),
      ),
      findsOneWidget,
    );
    await tap(t, 'Workout');
    await tap(t, 'Save');
    final saved = (await LocalStorageService().load()).single;
    expect(saved.sections[PlaylistKind.workout]!.map((e) => e.song.id), [
      'B1',
      'A1',
    ]);
  });

  testWidgets(
    'a collapsed section stays closed after scrolling through a long workout',
    (t) async {
      final original = ride('long');
      final plan = Ride(
        id: original.id,
        name: original.name,
        createdAt: original.createdAt,
        updatedAt: original.updatedAt,
        sections: {
          PlaylistKind.pre: [track('Intro')],
          PlaylistKind.workout: [for (var i = 0; i < 15; i++) track('W$i')],
          PlaylistKind.post: [track('End')],
        },
      );
      await launch(t, rides: [plan]);
      await tap(t, 'Classes');
      await tap(t, 'Edit');
      await tap(t, 'Pre-Workout');
      final list = find.byType(Scrollable).first;
      await t.scrollUntilVisible(
        find.text('Post-Workout'),
        420,
        scrollable: list,
      );
      await t.pumpAndSettle();
      await tap(t, 'Post-Workout');
      await t.scrollUntilVisible(
        find.text('Pre-Workout'),
        -420,
        scrollable: list,
      );
      await t.pumpAndSettle();
      expect(_in(PlaylistKind.pre, find.text('1 song')), findsOneWidget);
      expect(find.text('1. Track Intro'), findsNothing);
      expect(find.text('1. Track W0'), findsOneWidget);
      await tap(t, 'Workout');
      expect(find.text('Post-Workout').hitTestable(), findsOneWidget);
      expect(find.text('Add Song'), findsNothing);
    },
  );
}
