import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cycle_coach/features/backup/activity.dart';
import 'package:cycle_coach/features/backup/class_files.dart';
import 'package:cycle_coach/features/backup/recovery.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'fixtures.dart';

class _Library extends FakeMusic {
  _Library(this.rows);
  final List<Entry> rows;
  int searches = 0;
  final issues = <String, LibraryIssue>{};
  @override
  Future<bool> available(Entry e) async {
    if (issues[e.song.title] case final issue?) throw issue;
    return super.available(e);
  }

  @override
  Future<MusicPage> browse({
    String query = '',
    String? playlist,
    int offset = 0,
  }) async {
    searches++;
    return (
      tracks: rows,
      playlists: <({String id, String name})>[],
      nextOffset: null,
    );
  }
}

Ride _plan(Entry song) => Ride(
  id: 'one',
  name: 'Studio',
  updatedAt: DateTime(2026),
  createdAt: DateTime(2025),
  shufflePre: true,
  shufflePost: true,
  sections: {
    PlaylistKind.workout: [song, song.duplicate()],
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the TestFlight example opens, stays silent and shares again', () {
    final raw = File('docs/studio-check.cyclecoach').readAsStringSync();
    final plan = readPlans(raw).single;
    expect(plan.duration.inSeconds, 90);
    expect(plan.entries.length, 4);
    expect(plan.entries.expand((e) => e.cues).length, 6);
    expect(plan.entries.every((e) => e.song.source == 'demo'), isTrue);
    expect(readPlans(exportPlans([plan])).single.toJson(), plan.toJson());
  });

  test('the active service never falls back to another provider’s ID', () {
    final apple = FakeMusic();
    final spotify = FakeMusic()..source = 'spotify';
    final original = track('1');
    final other = Entry(
      original.song.copyWith(source: 'spotify', spotifyId: 'two'),
    );
    expect(apple.trackId(original), '1');
    expect(apple.trackId(other), isNull);
    expect(spotify.trackId(original), isNull);
    // Old song payloads still round trip, with no dormant playback connector.
    expect(Entry.fromJson(other.toJson()).song.spotifyId, 'two');
    expect(spotify.trackId(other), isNull);
    expect(
      spotify.trackId(Entry(other.song.copyWith(spotifyId: null))),
      isNull,
    );
  });

  test(
    'class files and legacy text strip device ids, URLs and foreign playback sources',
    () {
      final base = track('1');
      final plan = _plan(
        Entry(
          base.song.copyWith(
            appleMusicId: 'private phone ID',
            spotifyId: 'foreign ID',
            previewUrl: 'https://sample.invalid',
            artworkUrl: 'https://sample.invalid',
          ),
          base.cues,
          'Hill climb',
        ),
      );
      final raw = exportPlans([plan]);
      expect(raw, isNot(contains('private phone ID')));
      expect(raw, isNot(contains('foreign ID')));
      expect(raw, isNot(contains('sample.invalid')));
      for (final text in [
        raw,
        encodeLibrary([plan]),
      ]) {
        final read = readPlans(text).single;
        expect(read.shufflePre && read.shufflePost, isTrue);
        for (final e in read.entries) {
          expect(e.song.source, 'missing');
          expect(e.song.appleMusicId, isNull);
          expect(e.song.previewUrl, isNull);
          expect(e.song.artworkUrl, isNull);
          expect(e.theme, 'Hill climb');
          expect(e.cues.single.title, cue.title);
          expect(e.cues.single.offset, cue.offset);
        }
      }
    },
  );

  test(
    'portable ratings survive edits without transferring device IDs',
    () async {
      final clean = track(
        'A',
      ).withLibrarySongId('private-clean', rating: 'Clean');
      final explicit = track(
        'A',
      ).withLibrarySongId('local-explicit', rating: 'Explicit');
      final raw = exportPlans([_plan(clean)]);
      expect(raw, isNot(contains('private-clean')));
      final plans = readPlans(raw);
      final restored = plans.single
          .duplicate('Restored')
          .entries
          .first
          .withTheme('Climb')
          .withCues([]);
      expect(Entry.fromJson(restored.toJson()).rating, 'Clean');
      expect(restored.recording, isNull);
      for (final wrong in [explicit, track('A')]) {
        final result = await matchPlans(plans, _Library([wrong]));
        expect(
          result.single.entries.every((e) => e.librarySongId == null),
          isTrue,
        );
        expect(result.single.entries.first.rating, 'Clean');
      }
      final local = clean.withLibrarySongId('local-clean', rating: 'Clean');
      final result = await matchPlans(plans, _Library([explicit, local]));
      expect(result.single.entries.first.librarySongId, 'local-clean');
      expect(result.single.entries.first.rating, 'Clean');
    },
  );

  test('a backup cannot hide an instruction under another cue', () {
    final entry = track(
      'A',
    ).withCues([cue, cue.copyWith(id: 'two', title: 'Sit')]);
    expect(() => readPlans(exportPlans([_plan(entry)])), throwsFormatException);
    // Preserve previously saved local data so it can be repaired in Edit.
    expect(
      decodeLibrary(encodeLibrary([_plan(entry)])).single.entries.first.cues,
      hasLength(2),
    );
  });

  test('rejects damaged, unsupported and oversized input', () {
    final good = encodeLibrary([ride('1')]);
    for (final data in [
      'bad',
      '{}',
      good.replaceAll('"version":2', '"version":77'),
      good.replaceAll('"B1"', '"A1"'),
      'a' * (maxFileSize + 1),
    ]) {
      expect(() => readPlans(data), throwsFormatException);
    }
  });

  test(
    'matches repeated titles once with local IDs and retains distinct cues and themes',
    () async {
      final song = track('A').withTheme('Sprint');
      final input = readPlans(exportPlans([_plan(song)]));
      final local = Entry(song.song.copyWith(appleMusicId: 'mine'));
      final library = _Library([local]);
      final result = (await matchPlans(input, library)).single;
      expect(library.searches, 1);
      expect(library.checked, hasLength(1));
      expect(result.entries.map((e) => e.song.id).toSet(), hasLength(2));
      for (final e in result.entries) {
        expect(e.song.appleMusicId, 'mine');
        expect(e.theme, 'Sprint');
        expect(e.cues.single.title, 'Climb');
      }
      expect(library.calls, isEmpty);
    },
  );

  test(
    'ambiguous, unavailable, foreign or shortened recordings stay unlinked',
    () async {
      final song = track('A');
      final input = readPlans(exportPlans([_plan(song)]));
      for (final library in [
        _Library([song, song.duplicate()]),
        _Library([song])..failLoad = true,
        _Library([Entry(song.song.copyWith(source: 'spotify'))]),
        _Library([
          Entry(song.song.copyWith(duration: const Duration(seconds: 40))),
        ]),
        _Library([Entry(song.song.copyWith(artist: 'Other artist'))]),
      ]) {
        final result = (await matchPlans(input, library)).single;
        expect(result.entries.first.song.appleMusicId, isNull);
      }
    },
  );

  test(
    'checks share results only within a run and for identical recordings',
    () async {
      final original = track('A').withLibrarySongId('one', rating: 'Clean');
      final another = original.duplicate().withTheme('Climb');
      final otherCopy = original.duplicate().withLibrarySongId(
        'two',
        rating: 'Explicit',
      );
      final music = FakeMusic()..failLoad = true;
      final entries = [original, another, otherCopy];
      final failures = await checkTracks(entries, music);
      expect(failures.keys, entries.map((e) => e.song.id));
      expect(music.checked, hasLength(2));
      music.failLoad = false;
      expect(await checkTracks(entries, music), isEmpty);
      expect(music.checked, hasLength(4));
    },
  );

  test('a song lookup problem leaves only that track unlinked', () async {
    final original = ride('1');
    final plans = readPlans(exportPlans([original]));
    final library = _Library(original.entries.toList());
    library.issues['Track A1'] = const LibraryIssue('ambiguous');
    final result = (await matchPlans(plans, library)).single;
    expect(result.entries.map((e) => e.song.appleMusicId), [null, 'B1', 'C1']);
    library.issues['Track A1'] = const LibraryIssue('denied');
    await expectLater(matchPlans(plans, library), throwsA(isA<LibraryIssue>()));
  });

  test(
    'file operations and class playback cannot overlap in either order',
    () async {
      final guard = LibraryActivity();
      addTearDown(guard.dispose);
      final pending = Completer<void>();
      final writing = guard.transfer(() => pending.future);
      expect(guard.beginSession(), isFalse);
      pending.complete();
      await writing;
      expect(guard.beginSession(), isTrue);
      var called = false;
      await expectLater(
        guard.transfer(() async => called = true),
        throwsA(isA<LibraryBusy>()),
      );
      expect(called, isFalse);
      guard.endSession();
      await expectLater(
        guard.transfer<void>(() async => throw StateError('disk')),
        throwsStateError,
      );
      expect(guard.idle, isTrue);
    },
  );

  testWidgets(
    'live changes persist but history waits until end, then supports recovery and erase',
    (t) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final repo = container.read(classesProvider.notifier);
      final gate = container.read(activityProvider.notifier);
      final history = container.read(recoveryProvider);
      final initial = ride('1');
      await repo.save(initial);
      expect(gate.beginSession(), isTrue);
      await repo.saveLiveEntry(
        initial.id,
        initial.entries.first.withTheme('First'),
      );
      await repo.saveLiveEntry(
        initial.id,
        initial.entries.first.withTheme('Second'),
      );
      await t.pump(const Duration(seconds: 5));
      expect(
        (await LocalStorageService().load()).single.entries.first.theme,
        'Second',
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(Recovery.key), isFalse);
      await expectLater(repo.clearLibrary(), throwsA(isA<LibraryBusy>()));
      gate.endSession();
      await t.pump(Duration.zero);
      final version = (await history.read()).items.single;
      expect(version.deleted, isFalse);
      expect(version.ride.entries.first.theme, isEmpty);
      await repo.delete(initial.id);
      await t.pump(Duration.zero);
      final deleted = (await history.read()).items.first;
      expect(deleted.deleted, isTrue);
      expect(deleted.ride.entries.first.theme, 'Second');
      await repo.importCopies([deleted.ride]);
      expect((await LocalStorageService().load()).single.id, isNot(initial.id));
      await history.markExported();
      await repo.clearLibrary();
      await t.pump(Duration.zero);
      expect((await history.read()).items, isEmpty);
      expect(prefs.containsKey(Recovery.exportedKey), isFalse);
    },
  );

  test('recovery ignores expired and malformed entries', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(Recovery.key, [
      'garbage',
      jsonEncode({
        'saved': DateTime.now()
            .subtract(const Duration(days: 31))
            .toIso8601String(),
        'deleted': true,
        'ride': ride('1').toJson(),
      }),
    ]);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect((await container.read(recoveryProvider).read()).items, isEmpty);
  });
}
