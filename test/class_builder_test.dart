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

  testWidgets(
    'Save periodically without creating another class or reusing the current draft as history',
    (t) async {
      await launch(t, empty: true, size: const Size(320, 568));
      await tap(t, 'Create Class');
      await t.enterText(find.byType(TextField).first, 'First draft');
      await tap(t, 'Add Song');
      await tap(t, 'Use silent demo tracks');
      await tap(t, 'Warm-up');
      await tap(t, 'Add (1)');
      await tap(t, 'Save');
      final first = (await LocalStorageService().load()).single;
      await tap(t, 'Back to editing');
      expect(find.text('Edit Class'), findsOneWidget);
      expect(find.text('First draft'), findsOneWidget);
      expect(find.text('1. Warm-up'), findsOneWidget);
      expect(t.testTextInput.isVisible, isFalse);

      await tap(t, 'Add Song');
      await tap(t, 'Use silent demo tracks');
      await tap(t, 'Prior Classes');
      expect(find.text('Warm-up'), findsNothing);
      await tap(t, 'Songs');
      await tap(t, 'Rolling hills');
      await tap(t, 'Add (1)');
      await t.enterText(find.byType(TextField).first, 'Finished ride');
      await tap(t, 'Save');
      final next = (await LocalStorageService().load()).single;
      expect(next.id, first.id);
      expect(next.createdAt, first.createdAt);
      expect(next.name, 'Finished ride');
      expect(next.entries.first.song.id, first.entries.single.song.id);
      expect(next.entries.map((e) => e.song.title), [
        'Warm-up',
        'Rolling hills',
      ]);

      await tap(t, 'Back to editing');
      await t.enterText(find.byType(TextField).first, 'Unsaved change');
      await t.tap(find.byType(BackButton).first);
      await t.pumpAndSettle();
      await tap(t, 'Discard');
      await tap(t, 'Classes');
      expect(find.text('Finished ride'), findsOneWidget);
      expect(find.text('First draft'), findsNothing);
      expect(find.text('Unsaved change'), findsNothing);
      await tap(t, 'Edit');
      expect(find.text('2. Rolling hills'), findsOneWidget);
    },
  );

  testWidgets(
    'Back to editing preserves scroll, folds and saved state on an existing class',
    (t) async {
      final original = sampleRide();
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await launch(t, rides: [original], size: const Size(320, 568));
      await tap(t, 'Edit');
      await tap(t, 'Pre-Workout');
      final scroll = find.byType(Scrollable).first;
      await t.scrollUntilVisible(
        find.text('Start Over'),
        260,
        scrollable: scroll,
      );
      await t.pumpAndSettle();
      final position = t.state<ScrollableState>(scroll).position;
      final offset = position.pixels;
      expect(offset, greaterThan(200));
      await tap(t, 'Save');
      expect(find.text('Back to editing').hitTestable(), findsOneWidget);
      await tap(t, 'Back to editing');
      expect(position.pixels, closeTo(offset, 1));
      expect(find.text('Start Over').hitTestable(), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Class name'),
        -200,
        scrollable: scroll,
      );
      await t.pumpAndSettle();
      expect(find.text('1. Warm-up'), findsNothing);
      expect(find.text('1. Cadence push'), findsOneWidget);
      await tap(t, 'Save');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Edit Class'), findsOneWidget);
      await t.tap(find.byType(BackButton).first);
      await t.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
      expect(find.text('Cycle Coach'), findsOneWidget);
      expect((await LocalStorageService().load()).single.id, original.id);
    },
  );

  for (final (kind, target, expected) in [
    (PlaylistKind.workout, 'B1', ['A1', 'A1', 'B1']),
    (PlaylistKind.post, 'C1', ['A1', 'C1']),
  ]) {
    testWidgets('Paste above Track $target is in the row and works once', (
      t,
    ) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final base = ride('1');
      final source = base.entries.first.withTheme('Hill repeats');
      await launch(
        t,
        size: const Size(320, 568),
        rides: [base.replaceEntry(source)],
      );
      await tap(t, 'Edit');
      expect(find.text('Paste'), findsNothing);
      final menu = _in(
        PlaylistKind.workout,
        find.byTooltip('Track options'),
      ).first;
      await t.ensureVisible(menu);
      await t.pumpAndSettle();
      await t.tap(menu);
      await t.pumpAndSettle();
      await tap(t, 'Copy song');
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await t.ensureVisible(menu);
      await t.pumpAndSettle();
      await t.tap(menu);
      await t.pumpAndSettle();
      expect(find.text('Copy song'), findsOneWidget);
      expect(find.text('Paste above'), findsNothing);
      expect(find.text('Paste below'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Paste'),
        ),
        findsNothing,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      final targetButton = _in(
        kind,
        find.byTooltip('Paste above Track $target'),
      );
      await t.scrollUntilVisible(
        targetButton,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: targetButton,
          matching: find.byIcon(Icons.arrow_upward_rounded),
        ),
        findsOneWidget,
      );
      expect(targetButton.hitTestable(), findsOneWidget);
      await t.tap(targetButton);
      await t.pumpAndSettle();
      expect(find.text('Paste'), findsNothing);
      expect(find.text('Paste Song'), findsNothing);
      await tap(t, 'Save');
      await tap(t, 'Home');
      final saved = (await LocalStorageService().load()).single;
      final tracks = saved.sections[kind]!;
      expect(tracks.map((e) => e.song.appleMusicId), expected);
      final pasted = tracks[tracks.length - 2];
      expect(pasted.song.id, isNot(source.song.id));
      expect(pasted.theme, source.theme);
      expect(pasted.cues.single.id, isNot(source.cues.single.id));
      expect(pasted.cues.single.offset, source.cues.single.offset);
      expect(saved.entries.first.theme, source.theme);
    });
  }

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
    for (final label in ['Open player', 'Back to editing', 'Classes', 'Home']) {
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
      final workout = find.byKey(const ValueKey('header-workout'));
      final open = t.getTopLeft(workout).dy;
      await t.tap(find.text('Pre-Workout'));
      await t.pump();
      await t.pump(AppMotion.expand ~/ 2);
      final mid = t.getTopLeft(workout).dy;
      await t.pumpAndSettle();
      expect(mid, lessThan(open));
      expect(mid, greaterThan(t.getTopLeft(workout).dy));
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

  testWidgets('header adds to a closed section on a narrow phone', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await launch(t, empty: true, size: const Size(320, 568));
    await tap(t, 'Create Class');
    await t.enterText(find.byType(TextField).first, 'Morning');
    await tap(t, 'Pre-Workout');
    await tap(t, 'Workout');
    final add = find.byTooltip('Add song to Workout');
    await t.ensureVisible(add);
    await t.pumpAndSettle();
    await t.tap(add);
    await t.pumpAndSettle();
    await tap(t, 'Use silent demo tracks');
    await tap(t, 'Warm-up');
    await tap(t, 'Add (1)');
    expect(_in(PlaylistKind.workout, find.text('1. Warm-up')), findsOneWidget);
    expect(find.text('OK'), findsNothing);
    expect(t.testTextInput.isVisible, isFalse);
    await tap(t, 'Save');
    await tap(t, 'Classes');
    await tap(t, 'Edit');
    expect(_in(PlaylistKind.workout, find.text('1. Warm-up')), findsOneWidget);
    expect(_in(PlaylistKind.pre, find.text('0 songs')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'section clear confirms the exact scope and stays in the draft until Save',
    (t) async {
      final original = sampleRide();
      await launch(t, rides: [original]);
      await tap(t, 'Classes');
      await tap(t, 'Edit');
      final clear = find.byTooltip('Clear all songs in Workout');
      await t.ensureVisible(clear);
      await t.pumpAndSettle();
      await t.tap(clear);
      await t.pumpAndSettle();
      expect(find.text('Clear Workout?'), findsOneWidget);
      expect(find.textContaining('Remove 2 songs'), findsOneWidget);
      await tap(t, 'Cancel');
      expect(find.text('1. Cadence push'), findsOneWidget);
      await t.tap(clear);
      await t.pumpAndSettle();
      await tap(t, 'Clear all');
      expect(_in(PlaylistKind.workout, find.text('0 songs')), findsOneWidget);
      await t.ensureVisible(clear);
      await t.pumpAndSettle();
      await t.tap(clear);
      await t.pumpAndSettle();
      expect(find.text('Clear Workout?'), findsNothing);
      expect(_in(PlaylistKind.workout, find.text('Add Song')), findsOneWidget);
      expect((await LocalStorageService().load()).single.entries, hasLength(4));
      await tap(t, 'Save');
      await tap(t, 'Classes');
      final saved = (await LocalStorageService().load()).single;
      expect(saved.sections[PlaylistKind.workout], isEmpty);
      for (final k in [PlaylistKind.pre, PlaylistKind.post]) {
        expect(
          saved.sections[k]!.single.toJson(),
          original.sections[k]!.single.toJson(),
        );
      }
    },
  );

  testWidgets(
    'Select checks placements across sections and preserves another copy',
    (t) async {
      final original = sampleRide();
      final sameSong = original.sections[PlaylistKind.workout]!.first
          .duplicate()
          .withTheme('Again');
      final plan = Ride(
        id: original.id,
        name: 'Session',
        updatedAt: original.updatedAt,
        createdAt: original.createdAt,
        sections: {
          ...original.sections,
          PlaylistKind.post: [sameSong],
        },
      );
      await launch(t, rides: [plan]);
      await tap(t, 'Classes');
      await tap(t, 'Edit');
      await t.tap(find.byTooltip('Track options').first);
      await t.pumpAndSettle();
      await tap(t, 'Select');
      expect(find.text('1 selected'), findsOneWidget);
      await tap(t, '1. Cadence push');
      expect(find.text('2 selected'), findsOneWidget);
      await tap(t, 'Delete');
      expect(find.text('Delete 2 songs?'), findsOneWidget);
      await tap(t, 'Cancel');
      expect(find.text('2 selected'), findsOneWidget);
      await tap(t, 'Delete');
      await t.tap(find.widgetWithText(FilledButton, 'Delete'));
      await t.pumpAndSettle();
      expect(find.text('1. Warm-up'), findsNothing);
      expect(find.text('1. Rolling hills'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
      await tap(t, 'Save');
      await tap(t, 'Classes');
      final saved = (await LocalStorageService().load()).single;
      expect(saved.sections[PlaylistKind.pre], isEmpty);
      expect(
        saved.sections[PlaylistKind.workout]!.single.song.id,
        original.sections[PlaylistKind.workout]!.last.song.id,
      );
      expect(
        saved.sections[PlaylistKind.post]!.single.toJson(),
        sameSong.toJson(),
      );
    },
  );

  testWidgets('back cancels selection without making the draft dirty', (
    t,
  ) async {
    await launch(t, rides: [ride('1')]);
    await tap(t, 'Classes');
    await tap(t, 'Edit');
    await t.tap(find.byTooltip('Track options').first);
    await t.pumpAndSettle();
    await tap(t, 'Select');
    await tap(t, '1. Track A1');
    expect(find.text('0 selected'), findsOneWidget);
    await tap(t, 'Delete');
    expect(find.byType(AlertDialog), findsNothing);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('Save'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Classes'), findsOneWidget);
    expect(find.text('Discard changes?'), findsNothing);
  });

  testWidgets('Select keeps the chosen row visible deep in a long section', (
    t,
  ) async {
    final base = ride('long');
    final plan = Ride(
      id: base.id,
      name: base.name,
      createdAt: base.createdAt,
      updatedAt: base.updatedAt,
      sections: {
        PlaylistKind.workout: [for (var i = 0; i < 30; i++) track('W$i')],
      },
    );
    await launch(t, rides: [plan], size: const Size(375, 667));
    await tap(t, 'Classes');
    await tap(t, 'Edit');
    final song = find.text('14. Track W13');
    await t.scrollUntilVisible(
      song,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(t.element(song), alignment: .4);
    await t.pumpAndSettle();
    final options = find.descendant(
      of: find.byKey(const ValueKey('W13')),
      matching: find.byTooltip('Track options'),
    );
    await t.tap(options);
    await t.pumpAndSettle();
    await tap(t, 'Select');
    expect(song.hitTestable(), findsOneWidget);
    expect(find.byTooltip('Add song to Workout'), findsNothing);
    expect(find.byTooltip('Clear all songs in Workout'), findsNothing);
    await t.tap(find.byTooltip('Cancel selection'));
    await t.pumpAndSettle();
    expect(song.hitTestable(), findsOneWidget);
  });

  testWidgets('holding a song title lifts its row before moving it', (t) async {
    await launch(t, rides: [ride('1')]);
    await tap(t, 'Classes');
    await tap(t, 'Edit');
    final title = find.text('1. Track A1');
    final finger = await t.startGesture(t.getCenter(title));
    await t.pump(const Duration(milliseconds: 550));
    await t.pump(const Duration(milliseconds: 210));
    final floating = find.byKey(const ValueKey('moving-song'));
    expect(floating, findsOneWidget);
    expect(
      t
          .widget<Material>(
            find
                .descendant(of: floating, matching: find.byType(Material))
                .first,
          )
          .elevation,
      greaterThan(10),
    );
    for (var step = 0; step < 9; step++) {
      await finger.moveBy(const Offset(0, 16));
      await t.pump(const Duration(milliseconds: 24));
    }
    await finger.up();
    await t.pumpAndSettle();
    expect(floating, findsNothing);
    expect(find.text('2. Track A1'), findsOneWidget);
  });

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
    'only the active section stays pinned, including after collapsing it',
    (t) async {
      final base = ride('sticky');
      final plan = Ride(
        id: base.id,
        name: base.name,
        createdAt: base.createdAt,
        updatedAt: base.updatedAt,
        sections: {
          for (final kind in PlaylistKind.values)
            kind: [for (var i = 0; i < 7; i++) track('${kind.name}$i')],
        },
      );
      await launch(t, rides: [plan], size: const Size(375, 667));
      await tap(t, 'Classes');
      await tap(t, 'Edit');
      final scroll = find.byType(Scrollable).first;
      final top = t.getTopLeft(scroll).dy;
      for (final kind in PlaylistKind.values) {
        final target = find.text('5. Track ${kind.name}4');
        await t.scrollUntilVisible(target, 200, scrollable: scroll);
        await t.pumpAndSettle();
        final header = find.byKey(ValueKey('header-${kind.name}'));
        expect(t.getTopLeft(header).dy, closeTo(top, 1));
        expect(find.text(kind.title).hitTestable(), findsOneWidget);
        final add = find.byTooltip('Add song to ${kind.title}');
        final clear = find.byTooltip('Clear all songs in ${kind.title}');
        expect(add.hitTestable(), findsOneWidget);
        expect(clear.hitTestable(), findsOneWidget);
        expect(t.getCenter(add).dy, closeTo(t.getCenter(clear).dy, 1));
        expect(
          t.getCenter(add).dy,
          closeTo(t.getCenter(find.text(kind.title)).dy, 1),
        );
        await t.drag(scroll, const Offset(0, -90));
        await t.pumpAndSettle();
        expect(t.getTopLeft(header).dy, closeTo(top, 1));
        if (kind == PlaylistKind.workout) {
          await tap(t, 'Workout');
          expect(find.text('Post-Workout').hitTestable(), findsOneWidget);
          expect(target, findsNothing);
        }
      }
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('Discard changes?'), findsNothing);
    },
  );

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
