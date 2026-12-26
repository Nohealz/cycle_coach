import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/features/classes/domain/models/class_model.dart';
import 'package:cycle_coach/features/classes/domain/models/song_ref.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'fixtures.dart';

class FailingStore extends LocalStorageService {
  bool fail = true;
  @override
  Future<void> save(List<Ride> rides) async {
    if (fail) throw StateError('disk full');
    return super.save(rides);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'migration preserves old records and splits shared songs and cues',
    () async {
      final db = LocalStorageService();
      final old = jsonEncode([
        for (final id in ['one', 'two'])
          ClassModel(
            id: id,
            name: id,
            createdAt: DateTime(2025),
            updatedAt: DateTime(2025),
            prePlaylist: [],
            workoutPlaylist: [const SongRef(songId: 'A', orderIndex: 0)],
            postPlaylist: [],
            shufflePre: false,
            shufflePost: false,
          ),
      ]);
      SharedPreferences.setMockInitialValues({
        'classes': old,
        'songs': jsonEncode({'A': track('A').song}),
        'cues': jsonEncode({
          'A': [cue],
        }),
      });
      final rides = await db.load();
      final a = rides.first.entries.single, b = rides.last.entries.single;
      expect(a.song.id, isNot(b.song.id));
      expect(a.cues.single.id, isNot(b.cues.single.id));
      final repo = ClassRepo(db);
      addTearDown(repo.dispose);
      await repo.save(rides.first.replaceEntry(a.withCues([])));
      final reopened = await db.load();
      expect(reopened.first.entries.single.cues, isEmpty);
      expect(reopened.last.entries.single.cues.single.title, 'Climb');
      expect((await SharedPreferences.getInstance()).getString('classes'), old);
    },
  );
  test(
    'cached snapshots retain ordering and reject conflicts across classes',
    () async {
      final db = LocalStorageService();
      final first = ride('1'), second = ride('2');
      await db.save([first, second]);
      final updated = first.replaceEntry(
        first.entries.first.withTheme('Sprint'),
      );
      final expected = [second, updated];
      await db.save(expected);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(LocalStorageService.key), encodeLibrary(expected));
      final conflict = Ride(
        id: '3',
        name: 'Conflict',
        createdAt: first.createdAt,
        updatedAt: first.updatedAt,
        sections: second.sections,
      );
      await expectLater(db.save([second, conflict]), throwsFormatException);
      expect(encodeLibrary(await db.load()), encodeLibrary(expected));
      await db.save([]);
      expect(await db.load(), isEmpty);
    },
  );
  test('cold writes wait for load and run in order', () async {
    final db = LocalStorageService();
    await db.save([ride('1')]);
    final repo = ClassRepo(db);
    addTearDown(repo.dispose);
    await Future.wait([repo.save(ride('2')), repo.save(ride('3'))]);
    expect((await db.load()).map((r) => r.id), ['3', '2', '1']);
  });
  test('failed write does not publish state or poison retry', () async {
    final db = FailingStore();
    final repo = ClassRepo(db);
    addTearDown(repo.dispose);
    await expectLater(repo.save(ride('1')), throwsStateError);
    expect((await db.load()), isEmpty);
    db.fail = false;
    await repo.save(ride('2'));
    expect((await db.load()).single.id, '2');
  });
  test('corrupt snapshot cannot be overwritten by a new class', () async {
    SharedPreferences.setMockInitialValues({LocalStorageService.key: 'broken'});
    final repo = ClassRepo(LocalStorageService());
    addTearDown(repo.dispose);
    await expectLater(repo.save(ride('B')), throwsA(anything));
    expect(
      (await SharedPreferences.getInstance()).getString(
        LocalStorageService.key,
      ),
      'broken',
    );
  });
  test(
    'backup restore makes independent copies and rejects malformed records',
    () async {
      final db = LocalStorageService();
      final repo = ClassRepo(db);
      addTearDown(repo.dispose);
      final r = ride('A');
      await repo.save(r);
      final json = encodeLibrary([r]);
      await repo.importCopies(decodeLibrary(json));
      final result = await db.load();
      expect(result.length, 2);
      expect(
        result.first.entries.first.song.id,
        isNot(r.entries.first.song.id),
      );
      expect(
        result.first.entries.first.song.appleMusicId,
        r.entries.first.song.appleMusicId,
      );
      expect(() => decodeLibrary('{}'), throwsFormatException);
      expect(() => decodeLibrary(encodeLibrary([r, r])), throwsFormatException);
    },
  );
}
