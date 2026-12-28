import 'dart:async';
import 'package:cycle_coach/features/class_player/presentation/controls.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fixtures.dart';
import 'widget_helpers.dart';

class _SlowSeek extends FakeMusic {
  final pending = Completer<void>();
  @override
  Future<void> seek(Duration position) async {
    await pending.future;
    await super.seek(position);
  }
}

Future<CueEditor> openEditor(
  WidgetTester t, {
  Ride? plan,
  FakeMusic? music,
  Size size = const Size(390, 844),
}) async {
  await launch(t, rides: [plan ?? ride('1')], size: size, music: music);
  await tap(t, 'Edit');
  final edit = find.byTooltip('Edit cues').first;
  await t.ensureVisible(edit);
  await t.pumpAndSettle();
  await t.tap(edit);
  await t.pumpAndSettle();
  return t.widget<CueEditor>(find.byType(CueEditor));
}

void main() {
  useTestFonts();

  for (final (kind, colors, expected) in [
    (PlaylistKind.pre, true, const Color(0xff87caff)),
    (PlaylistKind.workout, true, lime),
    (PlaylistKind.post, true, const Color(0xffcbb1ff)),
    (PlaylistKind.pre, false, lime),
  ]) {
    testWidgets(
      'Track cues follows ${kind.title} with section colors $colors',
      (t) async {
        final base = ride('1');
        final plan = Ride(
          id: base.id,
          name: base.name,
          createdAt: base.createdAt,
          updatedAt: base.updatedAt,
          sections: {
            kind: [base.entries.first],
          },
        );
        await launch(t, rides: [plan], prefs: '{"colors":$colors}');
        await tap(t, 'Edit');
        final edit = find.byTooltip('Edit cues').first;
        await t.ensureVisible(edit);
        await t.pumpAndSettle();
        await t.tap(edit);
        await t.pumpAndSettle();

        ColorScheme scheme(Finder target) =>
            Theme.of(t.element(target)).colorScheme;
        Color? surface(Finder target) => t
            .widget<Material>(
              find.ancestor(of: target, matching: find.byType(Material)).first,
            )
            .color;
        expect(surface(find.text('Play')), expected);
        expect(scheme(find.byType(Slider)).primary, expected);
        expect(
          surface(find.text('Mark cue')),
          scheme(find.text('Play')).secondaryContainer,
        );
        if (expected != lime) {
          expect(
            surface(find.text('+10s')),
            isNot(scheme(find.byType(CueEditor)).secondaryContainer),
          );
        }
        await tap(t, 'Climb');
        expect(scheme(find.text('+1')).primary, expected);
        expect(surface(find.text('+1')), expected.withValues(alpha: .09));
        final time = find.descendant(
          of: find.byTooltip('Adjust cue time'),
          matching: find.text('00:45'),
        );
        expect(t.widget<Text>(time).style!.color, expected);
        await t.tap(find.byTooltip('Adjust cue time'));
        await t.pumpAndSettle();
        expect(
          scheme(find.byKey(const ValueKey('cue-time-slider'))).primary,
          expected,
        );
        expect(surface(find.text('Save')), expected);
        await tap(t, 'Cancel');
        await t.tap(find.byTooltip('Edit cue'));
        await t.pumpAndSettle();
        expect(scheme(find.byType(TextField)).primary, expected);
        expect(scheme(find.byTooltip('Save cue name')).primary, expected);
        await t.tap(find.byTooltip('Cancel rename'));
        await t.pumpAndSettle();
        await tap(t, 'Done');
      },
    );
  }

  testWidgets('Rapid edits keep every second during a slow MusicKit seek', (
    t,
  ) async {
    final music = _SlowSeek();
    final p = (await openEditor(t, music: music)).player;
    await tap(t, 'Play');
    await t.tap(find.text('Climb'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < 3; i++) {
      await t.tap(find.text('+1'));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(p.entry.cues.single.offset.inSeconds, 48);
    music.pending.complete();
    await t.pumpAndSettle();
    expect(music.calls.where((s) => s.startsWith('seek ')), [
      'seek 45',
      'seek 48',
    ]);
    expect(p.position.inSeconds, 48);
    await tap(t, 'Pause');
    await tap(t, 'Done');
  });

  testWidgets(
    'Inline cue rename cancels, keeps blanks, and commits with the keyboard or Done',
    (t) async {
      final music = FakeMusic();
      final p = (await openEditor(t, music: music)).player;
      await tap(t, 'Play');
      final before = [...music.calls];
      Future<void> typeName(String text) async {
        await t.tap(find.byTooltip('Edit cue'));
        await t.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Track cues'), findsOneWidget);
        expect(t.testTextInput.isVisible, isTrue);
        final field = find.byType(TextField);
        await t.enterText(field, text);
      }

      await typeName('Discard');
      await t.tap(find.byTooltip('Cancel rename'));
      await t.pumpAndSettle();
      expect(p.entry.cues.single, cue);
      await typeName('   ');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(p.entry.cues.single, cue);
      await typeName('Ride tall');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(p.entry.cues.single, cue.copyWith(title: 'Ride tall'));
      expect(music.calls, before);
      expect(p.playing, isTrue);
      await tap(t, 'Pause');
      await typeName('  Sprint  ');
      await tap(t, 'Done');
      await tap(t, 'Save');
      await tap(t, 'Home');
      expect(
        (await LocalStorageService().load()).single.entries.first.cues.single,
        cue.copyWith(title: 'Sprint'),
      );
    },
  );

  testWidgets(
    'The selected time opens only the slider and timestamp, preserving the name',
    (t) async {
      final p = (await openEditor(t)).player;
      await tap(t, 'Climb');
      await t.tap(find.byTooltip('Adjust cue time'));
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byKey(const ValueKey('cue-time-slider')), findsOneWidget);
      await t.enterText(find.byType(TextField), '00:38');
      await tap(t, 'Save');
      expect(
        p.entry.cues.single,
        cue.copyWith(offset: const Duration(seconds: 38)),
      );
      expect(p.position.inSeconds, 45);
      await tap(t, '+1');
      expect(p.entry.cues.single.offset.inSeconds, 39);
      expect(p.position.inSeconds, 39);
      await tap(t, 'Done');
    },
  );

  testWidgets(
    'Only the selected cue can move by a second and adjacent times are protected',
    (t) async {
      final base = ride('1');
      final entry = base.entries.first.withCues([
        for (final i in [0, 3, 239])
          cue.copyWith(
            id: 'id$i',
            title: 'Cue $i',
            offset: Duration(seconds: i),
          ),
      ]);
      final p = (await openEditor(t, plan: base.replaceEntry(entry))).player;
      final earlier = find.text('−1'), later = find.text('+1');
      bool enabled(Finder label) => t
          .widget<TextButton>(
            find.ancestor(of: label, matching: find.byType(TextButton)),
          )
          .enabled;
      expect(earlier, findsNothing);
      await tap(t, 'Cue 0');
      expect(enabled(earlier), isFalse);
      await tap(t, '+1');
      await tap(t, '+1');
      expect(enabled(later), isFalse);
      expect(p.position.inSeconds, 2);
      expect(p.entry.cues.map((e) => e.offset.inSeconds), [2, 3, 239]);
      await tap(t, 'Cue 3');
      expect(earlier, findsOneWidget);
      expect(enabled(earlier), isFalse);
      await tap(t, 'Cue 239');
      expect(enabled(later), isFalse);
      await tap(t, '−1');
      expect(p.position.inSeconds, 238);
      await tap(t, 'Done');
      await tap(t, 'Save');
      await tap(t, 'Home');
      final cues =
          (await LocalStorageService().load()).single.entries.first.cues;
      expect(cues.map((e) => e.offset.inSeconds), [2, 3, 238]);
      expect(cues.map((e) => e.id), ['id0', 'id3', 'id239']);
    },
  );
  testWidgets(
    'Nudging while playing seeks the selected cue without pausing on small displays',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final base = ride('1');
      final entry = base.entries.first.withCues([
        cue,
        cue.copyWith(
          id: '2',
          title: 'Finish',
          offset: const Duration(seconds: 60),
        ),
      ]);
      final music = FakeMusic();
      final p = (await openEditor(
        t,
        music: music,
        plan: base.replaceEntry(entry),
        size: const Size(320, 568),
      )).player;
      await tap(t, 'Play');
      await tap(t, 'Climb');
      await tap(t, '+1');
      await tap(t, '−1');
      expect(p.playing, isTrue);
      expect(music.calls.where((s) => s.startsWith('seek ')), [
        'seek 45',
        'seek 46',
        'seek 45',
      ]);
      await tap(t, 'Pause');
      await tap(t, 'Done');
    },
  );

  testWidgets(
    'Drag to zero pushes only the packed run and saves the new order',
    (t) async {
      final base = ride('1');
      final entry = base.entries.first.withCues([
        for (final i in [0, 1, 2, 20, 35])
          cue.copyWith(
            id: 'mark$i',
            title: 'Cue $i',
            offset: Duration(seconds: i),
          ),
      ]);
      final music = FakeMusic();
      final p = (await openEditor(
        t,
        music: music,
        plan: base.replaceEntry(entry),
      )).player;
      await tap(t, 'Play');
      final calls = [...music.calls];
      final handles = find.byIcon(Icons.drag_handle);
      expect(handles, findsNWidgets(5));
      final delta = t.getCenter(handles.first) - t.getCenter(handles.last);
      await t.timedDrag(
        handles.last,
        delta - const Offset(0, 24),
        const Duration(milliseconds: 580),
      );
      await t.pumpAndSettle();
      expect(p.entry.cues.map((c) => c.title), [
        'Cue 35',
        'Cue 0',
        'Cue 1',
        'Cue 2',
        'Cue 20',
      ]);
      expect(p.entry.cues.map((c) => c.offset.inSeconds), [0, 1, 2, 3, 20]);
      expect(music.calls, calls);
      expect(p.playing, isTrue);
      await tap(t, 'Pause');
      await tap(t, 'Done');
      await tap(t, 'Save');
      await tap(t, 'Home');
      await tap(t, 'Edit');
      await t.tap(find.byTooltip('Edit cues').first);
      await t.pumpAndSettle();
      final saved = t.widget<CueEditor>(find.byType(CueEditor)).player.entry;
      expect(saved.cues.map((c) => c.id), [
        'mark35',
        'mark0',
        'mark1',
        'mark2',
        'mark20',
      ]);
      expect(saved.cues.map((c) => c.offset.inSeconds), [0, 1, 2, 3, 20]);
    },
  );

  testWidgets('Holding a cue lifts it and moving down stops short of the end', (
    t,
  ) async {
    final base = ride('1');
    final entry = base.entries.first.withCues([
      cue.copyWith(id: 'start', title: 'Opening', offset: Duration.zero),
      cue.copyWith(
        id: 'end',
        title: 'Finish',
        offset: const Duration(seconds: 239),
      ),
    ]);
    final music = FakeMusic();
    final p = (await openEditor(
      t,
      music: music,
      plan: base.replaceEntry(entry),
    )).player;
    final finger = await t.startGesture(t.getCenter(find.text('Opening')));
    await t.pump(const Duration(milliseconds: 550));
    await t.pump(const Duration(milliseconds: 240));
    expect(find.byKey(const ValueKey('moving-cue')), findsOneWidget);
    for (int i = 0; i < 8; i++) {
      await finger.moveBy(const Offset(0, 12));
      await t.pump(const Duration(milliseconds: 30));
    }
    await finger.up();
    await t.pumpAndSettle();
    expect(p.entry.cues.map((c) => c.id), ['end', 'start']);
    expect(p.entry.cues.map((c) => c.offset.inSeconds), [238, 239]);
    expect(music.calls, isEmpty);
  });

  testWidgets(
    'Mark is immediate, uses whole seconds and never replaces a cue',
    (t) async {
      final music = FakeMusic();
      final editor = await openEditor(t, music: music);
      final p = editor.player;
      await tap(t, 'Play');
      final before = [...music.calls];
      for (final time in [0, 10, 45, 12, 20]) {
        music.seconds = time;
        await t.pump(const Duration(milliseconds: 350));
        await t.pumpAndSettle();
        await tap(t, 'Mark cue');
        if (time == 45) {
          expect(find.text('Already marked at 00:45'), findsOneWidget);
        }
        expect(find.byType(AlertDialog), findsNothing);
        expect(t.testTextInput.isVisible, isFalse);
        expect(music.playing, isTrue);
        expect(music.calls, before);
      }
      await tap(t, 'Pause');
      expect(p.entry.cues.map((c) => c.title), ['1', '2', '3', '4', 'Climb']);
      expect(p.entry.cues.map((c) => c.offset.inSeconds), [0, 10, 12, 20, 45]);
      final first = p.entry.cues.first;
      await t.tap(find.byTooltip('Edit cue').first);
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await t.enterText(find.byType(TextField).first, 'Easy spin');
      await t.tap(find.byTooltip('Save cue name'));
      await t.pumpAndSettle();
      expect(p.entry.cues.first.id, first.id);
      expect(p.entry.cues.first.offset, Duration.zero);
      expect(p.entry.cues.first.title, 'Easy spin');
      await tap(t, 'Done');
      expect((await LocalStorageService().load()).first.entries.first.cues, [
        cue,
      ]);
      await tap(t, 'Save');
      await tap(t, 'Home');
      expect(
        (await LocalStorageService().load()).first.entries.first.cues.map(
          (c) => c.title,
        ),
        ['Easy spin', '2', '3', '4', 'Climb'],
      );
    },
  );

  testWidgets(
    'Mark skips used numbers, floors the position and clamps song end',
    (t) async {
      final base = ride('1');
      final plan = base.replaceEntry(
        base.entries.first.withCues([cue.copyWith(title: '1')]),
      );
      final p = (await openEditor(t, plan: plan)).player;
      await p.seek(const Duration(milliseconds: 12345));
      await tap(t, 'Mark cue');
      await tap(t, 'Mark cue');
      expect(find.text('Already marked at 00:12'), findsOneWidget);
      await p.seek(p.length);
      await tap(t, 'Mark cue');
      expect(p.entry.cues.map((c) => c.title), ['2', '1', '3']);
      expect(p.entry.cues.map((c) => c.offset.inSeconds), [12, 45, 239]);
      await tap(t, 'Done');
    },
  );

  testWidgets('Pre-start player form accepts a blank name and saves the mark', (
    t,
  ) async {
    await launch(t);
    await openPlayerFromHome(t);
    await tap(t, 'Mark cue');
    expect(t.testTextInput.isVisible, isFalse);
    await tap(t, 'Save');
    final saved = (await LocalStorageService().load()).first.entries.first;
    expect(saved.cues.first.title, '1');
    expect(saved.cues.first.offset, Duration.zero);
  });

  for (final width in [320.0, 393.0, 430.0]) {
    testWidgets('Large ten-second targets are easy to reach at $width', (
      t,
    ) async {
      t.platformDispatcher.textScaleFactorTestValue = width == 320 ? 1.4 : 1.0;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final editor = await openEditor(
        t,
        size: Size(width, width == 320 ? 568 : 852),
      );
      final forward = find.byTooltip('Forward 10 seconds');
      final back = find.byTooltip('Back 10 seconds');
      for (final target in [back, forward]) {
        expect(target.hitTestable(), findsOneWidget);
        expect(t.getSize(target).height, greaterThanOrEqualTo(56));
        expect(t.getSize(target).width, greaterThanOrEqualTo(80));
      }
      expect(t.getCenter(back).dy, t.getCenter(forward).dy);
      await t.tap(forward);
      await t.pumpAndSettle();
      expect(editor.player.position, const Duration(seconds: 10));
      await tap(t, '+5s');
      expect(editor.player.position, const Duration(seconds: 15));
      await t.tap(back);
      await t.pumpAndSettle();
      expect(editor.player.position, const Duration(seconds: 5));
      await t.tap(back);
      await t.pumpAndSettle();
      expect(editor.player.position, Duration.zero);
      await tap(t, 'Done');
    });
  }
}
