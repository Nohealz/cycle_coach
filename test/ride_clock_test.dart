import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/features/home/presentation/ride_clock.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fixtures.dart';
import 'widget_helpers.dart';

Ride _plan({int pre = 0, int workout = 2700, int post = 0}) {
  final base = ride('clock');
  Entry song(String id, int seconds) {
    final entry = track(id);
    return Entry(entry.song.copyWith(duration: Duration(seconds: seconds)), [
      cue,
    ]);
  }

  return Ride(
    id: base.id,
    name: base.name,
    createdAt: base.createdAt,
    updatedAt: base.updatedAt,
    sections: {
      if (pre > 0) PlaylistKind.pre: [song('a', 120), song('b', pre - 120)],
      if (workout > 0) PlaylistKind.workout: [song('w', workout)],
      if (post > 0) PlaylistKind.post: [song('p', post)],
    },
  );
}

void main() {
  useTestFonts();
  for (final (pre, post) in [(2400, 2401), (2401, 2400)]) {
    testWidgets('Apply 40 minutes separately to pre $pre and post $post', (
      t,
    ) async {
      await launch(
        t,
        rides: [_plan(pre: pre, post: post)],
      );
      expect(find.text('Pre'), pre == 2400 ? findsOneWidget : findsNothing);
      expect(find.text('Post'), post == 2400 ? findsOneWidget : findsNothing);
      expect(find.text('Workout'), findsOneWidget);
      expect(find.text('40:00'), findsOneWidget);
      expect(find.text('40:01'), findsNothing);
      expect(find.text('45:00'), findsOneWidget);
      expect(find.text('85'), findsOneWidget);
      expect(find.text('min shown'), findsOneWidget);
      expect(find.textContaining('125:01'), findsOneWidget);
    });
  }

  testWidgets(
    'Long bookends stay in storage and playback but do not shrink the workout',
    (t) async {
      final music = await launch(t, rides: [_plan(pre: 3000, post: 3600)]);
      music.granted = true;
      expect(find.text('Pre'), findsNothing);
      expect(find.text('Post'), findsNothing);
      expect(find.text('45'), findsOneWidget);
      expect(find.textContaining('155:00'), findsOneWidget);
      await openPlayerFromHome(t);
      expect(music.checked, ['a', 'b', 'w', 'p']);
      expect(find.text('Pre'), findsOneWidget);
      expect(find.text('Post'), findsOneWidget);
      expect(
        (await LocalStorageService().load()).single.duration,
        const Duration(minutes: 155),
      );
    },
  );

  testWidgets(
    'The sample clock shows real times and inspects cues without saving or playing',
    (t) async {
      final music = await launch(t, empty: true);
      expect(find.text('13'), findsOneWidget);
      expect(find.text('02:30'), findsOneWidget);
      expect(find.text('07:30'), findsOneWidget);
      expect(find.text('03:00'), findsOneWidget);
      await tap(t, 'Workout');
      expect(find.text('6'), findsOneWidget);
      expect(find.text('cues'), findsOneWidget);
      await tap(t, 'Pre');
      expect(find.text('3'), findsOneWidget);
      await tap(t, 'Pre');
      expect(find.text('min'), findsOneWidget);
      expect(music.calls, isEmpty);
      expect(await LocalStorageService().load(), isEmpty);
    },
  );

  testWidgets('No empty clock when all available sections are hidden', (
    t,
  ) async {
    await launch(t, rides: [_plan(pre: 2700, workout: 0)]);
    expect(t.getSize(find.byType(RideClock)).height, 0);
    expect(find.text('Play').hitTestable(), findsOneWidget);
    expect(find.text('Edit').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'Home uses the active class and inspecting its clock leaves playback alone',
    (t) async {
      final music = await launch(
        t,
        rides: [ride('other'), _plan(pre: 480, post: 300)],
      );
      music.seconds = 4;
      await tap(t, 'Classes');
      await t.tap(find.text('Play').last);
      await t.pumpAndSettle();
      await tap(t, 'Play');
      await t.pageBack();
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('58'), findsOneWidget);
      expect(find.text('05:00'), findsOneWidget);
      final calls = [...music.calls];
      await tap(t, 'Workout');
      expect(find.text('cue'), findsOneWidget);
      expect(music.calls, calls);
      expect(music.playing, isTrue);
      await tap(t, 'Back to Live');
      await tap(t, 'Pause');
    },
  );

  testWidgets('Section colors and larger text work on a narrow Home card', (
    t,
  ) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await launch(
      t,
      size: const Size(320, 568),
      prefs: '{"colors":false}',
      rides: [_plan(pre: 480, post: 300)],
    );
    for (final kind in PlaylistKind.values) {
      final label = find.text(kind.label);
      expect(label.hitTestable(), findsOneWidget);
      expect(t.widget<Text>(label).style!.color, lime);
      expect(t.getSemantics(label).hint, 'Show cue count');
    }
    expect(find.text('Play').hitTestable(), findsOneWidget);
    expect(find.text('Edit').hitTestable(), findsOneWidget);
  });
}
