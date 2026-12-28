import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'package:flutter/cupertino.dart' show CupertinoSearchTextField;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fixtures.dart';
import 'widget_helpers.dart';
import 'prior_songs_test.dart' show plan;

class Library extends FakeMusic {
  @override
  Future<
    ({
      List<Entry> tracks,
      List<({String id, String name})> playlists,
      int? nextOffset,
    })
  >
  browse({String query = '', String? playlist, int offset = 0}) async => (
    tracks: [
      for (final id in ['A', 'B', 'C']) track(id).withCues([]).duplicate(),
    ],
    playlists: [(id: 'list', name: 'New mix')],
    nextOffset: null,
  );
}

final hills = track('A').withTheme('Hill repeats');
final sprint = hills.duplicate().withTheme('Speed intervals').withCues([
  cue.copyWith(id: 'a', title: 'Accelerate', offset: Duration.zero),
  cue.copyWith(id: 'b', title: 'Rest', offset: const Duration(seconds: 30)),
]);
final sources = [
  plan('Friday sprints', [sprint, track('B')]),
  plan('Road ride', [hills, track('C').withCues([])], day: 2),
];
Future<FakeMusic> open(WidgetTester t, {bool small = false}) async {
  if (small) {
    t.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  final music = await launch(
    t,
    rides: sources,
    size: small ? const Size(320, 568) : const Size(390, 844),
    music: Library(),
  );
  music.granted = true;
  await tap(t, 'Create Class');
  await t.enterText(find.byType(TextField).first, 'New ride');
  await tap(t, 'Add Song');
  return music;
}

Future<Ride> save(WidgetTester t) async {
  await tap(t, 'Save');
  await tap(t, 'Home');
  return (await LocalStorageService().load()).firstWhere(
    (r) => r.name == 'New ride',
  );
}

void main() {
  useTestFonts();
  testWidgets(
    'saved songs and cue sets can be copied without a music decision',
    (t) async {
      final music = await launch(
        t,
        rides: sources,
        music: Library(),
        accepted: false,
      );
      await tap(t, 'Create Class');
      await t.enterText(find.byType(TextField).first, 'New ride');
      await tap(t, 'Add Song');
      await tap(t, 'Prior Classes');
      expect(find.text('I agree'), findsNothing);
      await tap(t, 'Track A');
      await tap(t, 'Add (1)');
      await tap(t, 'Speed intervals');
      await tap(t, 'Use 2 cues and theme');
      final entry = (await save(t)).entries.single;
      expect(entry.song.appleMusicId, sprint.song.appleMusicId);
      expect(entry.song.id, isNot(sprint.song.id));
      expect(entry.cues.map((c) => c.offset.inSeconds), [0, 30]);
      expect(music.requests, 0);
      expect(music.checked, isEmpty);
      expect(music.calls, isEmpty);
    },
  );
  testWidgets(
    'one prior row, local theme search, back, reuse and add a new theme',
    (t) async {
      final music = await open(t);
      expect(find.text('2 cue sets'), findsOneWidget);
      await tap(t, 'Prior Classes');
      expect(find.text('Track A'), findsOneWidget);
      await t.enterText(find.byType(CupertinoSearchTextField), 'speed');
      await t.pumpAndSettle();
      expect(find.text('Track B'), findsNothing);
      await tap(t, 'Track A');
      await tap(t, 'Add (1)');
      expect(music.checked, hasLength(1));
      expect(find.text('Climb'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('speed'), findsOneWidget);
      await tap(t, 'Songs');
      await tap(t, 'Track A');
      expect(find.text('Add (1)'), findsNothing);
      await tap(t, 'Track A');
      await tap(t, 'Add (1)');
      await tap(t, 'Speed intervals');
      expect(find.text('Accelerate'), findsOneWidget);
      expect(find.text('Climb'), findsNothing);
      await tap(t, 'Use 2 cues and theme');
      final theme = find.widgetWithText(TextField, 'Speed intervals');
      await t.enterText(theme, 'New variation');
      final saved = await save(t);
      final e = saved.entries.single;
      expect(e.theme, 'New variation');
      expect(e.song.id, isNot(sprint.song.id));
      expect(e.cues.first.id, isNot(sprint.cues.first.id));
      expect(e.cues.last.offset, const Duration(seconds: 30));
      final rides = await LocalStorageService().load();
      expect(
        rides.firstWhere((r) => r.id == 'Friday sprints').entries.first.theme,
        'Speed intervals',
      );
      await tap(t, 'Create Class');
      await tap(t, 'Add Song');
      expect(find.text('3 cue sets'), findsOneWidget);
    },
  );
  testWidgets(
    'playlist selection checks once, reviews matches in tap order, keeps blanks',
    (t) async {
      final music = await open(t);
      await tap(t, 'Playlists');
      await tap(t, 'New mix');
      for (final id in ['B', 'A', 'C']) {
        await tap(t, 'Track $id');
      }
      await tap(t, 'Add (3)');
      expect(music.checked, hasLength(3));
      expect(find.text('Review cues'), findsOneWidget);
      expect(find.text('No prior cues'), findsOneWidget);
      await tap(t, 'Track A');
      await tap(t, 'Speed intervals');
      await tap(t, 'Use 2 cues and theme');
      await tap(t, 'Track B');
      await tap(t, 'No cues for this song');
      await tap(t, 'Add 3 songs');
      final entries = (await save(t)).entries.toList();
      expect(entries.map((e) => e.song.appleMusicId), ['B', 'A', 'C']);
      expect(entries.map((e) => e.cues.length), [0, 2, 0]);
      expect(entries[1].theme, 'Speed intervals');
      expect(music.checked, hasLength(3));
    },
  );
  testWidgets(
    'on narrow screens use no cues or skip the chooser for an uncued song',
    (t) async {
      await open(t, small: true);
      await tap(t, 'Prior Classes');
      await tap(t, 'Track A');
      await tap(t, 'Add (1)');
      await tap(t, 'Speed intervals');
      await tap(t, 'Add without cues');
      await tap(t, 'Add Song');
      await tap(t, 'Prior Classes');
      await tap(t, 'Track C');
      await tap(t, 'Add (1)');
      expect(find.text('Choose cues'), findsNothing);
      final entries = (await save(t)).entries.toList();
      expect(entries.map((e) => e.song.appleMusicId), ['A', 'C']);
      expect(entries.every((e) => e.cues.isEmpty && e.theme.isEmpty), isTrue);
    },
  );
}
