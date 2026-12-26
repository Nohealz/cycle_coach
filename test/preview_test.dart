import 'package:flutter_test/flutter_test.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/preview/preview_library.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/music/demo_tracks.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'fixtures.dart';

void main() {
  late Duration time;
  late PreviewClock clock;
  late PreviewLibrary library;
  setUp(() {
    time = Duration.zero;
    clock = PreviewClock(() => time);
    library = PreviewLibrary(clock);
  });

  test(
    'playlist example keeps both versions after restarting the preview',
    () async {
      final preview = PreviewLibrary(clock, sampleVersions: true);
      final page = await preview.browse(
        playlist: 'Warm-up spins',
        query: 'morning',
      );
      expect(page.tracks.map((e) => e.recording?.rating), [
        'Clean',
        'Explicit',
      ]);
      for (final track in page.tracks) {
        final saved = Entry.fromJson(track.toJson());
        expect(saved.recording?.playlistId, 'Warm-up spins');
        expect(saved.librarySongId, saved.song.appleMusicId);
        expect(await library.available(saved), isTrue);
        expect(
          await library.available(saved.withLibrarySongId('different')),
          isFalse,
        );
      }
    },
  );

  test(
    'the optional copy chooser uses fictional versions and stays off by default',
    () async {
      final preview = PreviewLibrary(clock, sampleCopies: true);
      final arc = (await preview.browse()).tracks.first;
      expect(await library.available(arc), isTrue);
      try {
        await preview.available(arc);
        fail('Expected a choice between recordings');
      } on LibraryIssue catch (issue) {
        expect(issue.code, 'ambiguous');
        expect(issue.copies.where((e) => e.playable), hasLength(2));
        final chosen = arc.withLibrarySongId(issue.copies.first.id);
        expect(await preview.available(chosen), isTrue);
        expect(await library.available(chosen), isTrue);
      }
    },
  );

  test(
    'a saved test track can be checked silently after a preview restart',
    () async {
      final song = (await library.browse()).tracks.first;
      final restarted = PreviewLibrary(clock);
      expect(
        await checkTracks([song], restarted, requestAccess: false),
        isEmpty,
      );
      restarted.access = false;
      expect(
        await checkTracks([song], restarted, requestAccess: false),
        contains(song.song.id),
      );
    },
  );

  test('paging, playlists, artist search and independent placements', () async {
    final all = <Entry>[];
    int? offset = 0;
    while (offset != null) {
      final page = await library.browse(offset: offset);
      all.addAll(page.tracks);
      offset = page.nextOffset;
    }
    final ids = all.map((t) => t.song.appleMusicId).toSet();
    expect(all, hasLength(30));
    expect(ids, hasLength(all.length));
    final lists = (await library.browse()).playlists;
    expect(lists, hasLength(4));
    final byPlaylist = <String?>{};
    for (final list in lists) {
      final page = await library.browse(playlist: list.id);
      byPlaylist.addAll(page.tracks.map((t) => t.song.appleMusicId));
    }
    expect(byPlaylist, ids);
    final artist = await library.browse(query: '  luMi VAle ');
    expect(artist.tracks, hasLength(4));
    final again = (await library.browse(query: 'morning arc')).tracks.single;
    expect(again.song.appleMusicId, all.first.song.appleMusicId);
    expect(again.song.id, isNot(all.first.song.id));
    expect((await library.browse(query: 'no such title')).tracks, isEmpty);
    expect(await library.available(track('arc')), isFalse);
    expect(trackProblem(again, FakeMusic()), contains('Relink'));
  });

  test(
    'denying permission blocks only the test library, then permits retry',
    () async {
      final song = (await library.browse()).tracks.first;
      library.access = false;
      await expectLater(library.browse(), throwsA(isA<LibraryIssue>()));
      final problems = await checkTracks([song, demoTracks().first], library);
      expect(problems.keys, [song.song.id]);
      library.access = true;
      expect(await checkTracks([song], library), isEmpty);
    },
  );

  testWidgets('silent and library starts have no artificial delay', (t) async {
    final song = (await library.browse()).tracks.first;
    for (final intro in [demoTracks().first, song]) {
      final player = RidePlayer(
        library,
        [
          (kind: PlaylistKind.pre, entry: intro),
          (kind: PlaylistKind.workout, entry: song.duplicate()),
        ],
        elapsed: clock.now,
        isSession: true,
        preferences: const Preferences({'fade': 8}),
      );
      await player.toggle();
      final future = player.startWorkout();
      await t.pump();
      expect(player.kind, PlaylistKind.workout);
      expect(player.playing, isTrue);
      await future;
      await player.close();
      player.dispose();
    }
  });

  test(
    'changing speed preserves time, pauses, cues and mixed queue transitions',
    () async {
      final demo = demoTracks().first.withCues([cue]);
      final song = (await library.browse()).tracks.first.withCues([cue]);
      final player = RidePlayer(
        library,
        [
          (kind: PlaylistKind.pre, entry: demo),
          (kind: PlaylistKind.workout, entry: song),
          (kind: PlaylistKind.post, entry: demo.duplicate()),
        ],
        elapsed: clock.now,
        preferences: const Preferences()
            .withValue(Pref.startWorkout, true)
            .withValue(Pref.loopPost, false),
      );
      addTearDown(player.dispose);
      await player.toggle();
      time += const Duration(seconds: 3);
      clock.speed = 4;
      time += const Duration(seconds: 8);
      await player.sample();
      expect(player.position.inSeconds, 35);
      expect(player.cues.warnsWithin(10), isTrue);
      await player.seek(const Duration(seconds: 146));
      time += const Duration(seconds: 1);
      await player.sample();
      expect(player.index, 1);
      expect(player.position, Duration.zero);
      time += const Duration(seconds: 5);
      clock.speed = 12;
      time += const Duration(seconds: 2);
      await player.sample();
      expect(player.position.inSeconds, 44);
      expect(player.cues.warnsWithin(10), isTrue);
      time += const Duration(milliseconds: 125);
      await player.toggle();
      expect(player.position.inMilliseconds, 45500);
      time += const Duration(minutes: 1);
      expect((await library.position()).position.inMilliseconds, 45500);
      await player.toggle();
      time += const Duration(seconds: 1);
      await player.sample();
      expect(player.position.inMilliseconds, 57500);
      expect(player.cues.current, cue);
      await player.seek(player.length - const Duration(seconds: 3));
      time += const Duration(seconds: 1);
      await player.sample();
      expect(player.index, 2);
      expect(player.playing, isTrue);
      time += const Duration(seconds: 13);
      await player.sample();
      expect(player.finished, isTrue);
      expect(player.remaining, Duration.zero);
    },
  );
}
