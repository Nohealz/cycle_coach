import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart'
    show ClassRepo;
import 'package:cycle_coach/features/classes/domain/sample_ride.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'fixtures.dart';

class LocalMusic extends FakeMusic implements SectionAudio {
  @override
  bool canFade = true;
  bool failStop = false;
  @override
  Future<void> stop() async {
    if (failStop) throw StateError('Stop failed');
    await super.stop();
  }

  final fade = Completer<void>();
  @override
  Future<void> fadeOut(Duration duration) {
    calls.add('fade ${duration.inMilliseconds}');
    return fade.future;
  }

  @override
  void useBackgroundPlayback(bool enabled, {bool inClass = false}) {}
}

const defaults = Preferences();
List<QueuedTrack> fullQueue() => [
  (kind: PlaylistKind.pre, entry: track('pre')),
  ...buildQueue(ride('1')),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LocalMusic music;
  late RidePlayer p;
  late Duration time;

  setUp(() {
    time = Duration.zero;
    music = LocalMusic();
    p = RidePlayer(music, fullQueue(), isSession: true, elapsed: () => time);
  });
  tearDown(() => p.dispose());

  test(
    'new session repeats pre until explicit start, including under lock',
    () async {
      await p.toggle();
      p.toggleLock();
      await p.startSection(PlaylistKind.workout);
      await p.seek(const Duration(seconds: 40));
      await p.select(2);
      await p.toggle();
      expect(p.position, Duration.zero);
      expect(p.playing, isTrue);
      music.ended = true;
      await p.sample();
      expect(p.index, 0);
      expect(music.current, 'pre');
      expect(p.playing, true);
      expect(p.workoutElapsed, Duration.zero);
    },
  );
  test(
    'fade is exclusive and workout clock ignores pre, pauses, seeks and cooldown',
    () async {
      await p.toggle();
      time += const Duration(seconds: 61);
      final start = p.startSection(PlaylistKind.workout);
      await p.startSection(PlaylistKind.workout);
      await p.select(3);
      await p.sample();
      expect(music.calls, ['load pre', 'play', 'fade 3000']);
      expect(p.transition, PlaylistKind.workout);
      time += const Duration(seconds: 3);
      music.fade.complete();
      await start;
      expect(p.playing, true);
      expect(p.index, 1);
      expect(p.workoutElapsed, Duration.zero);
      expect(music.calls, [
        'load pre',
        'play',
        'fade 3000',
        'stop',
        'load A1',
        'play',
      ]);
      time += const Duration(seconds: 8);
      await p.seek(const Duration(seconds: 100));
      await p.toggle();
      time += const Duration(minutes: 2);
      expect(p.workoutElapsed.inSeconds, 8);
      await p.toggle();
      time += const Duration(seconds: 10);
      music.canFade = false;
      await p.startSection(PlaylistKind.post);
      time += const Duration(seconds: 20);
      expect(p.workoutElapsed.inSeconds, 18);
      expect(music.calls.where((c) => c.startsWith('fade')).length, 1);
      expect(music.current, 'C1');
    },
  );
  test('both gates can wait, and Continue starts at the next song', () async {
    p.configure(
      defaults.withValue(Pref.loopPre, false).withValue(Pref.startPost, false),
    );
    await p.toggle();
    music.ended = true;
    await p.sample();
    expect(p.waiting, true);
    expect(music.playing, false);
    expect(p.position, p.length);
    await p.toggle();
    expect(p.index, 1);
    expect(p.playing, true);
    music.ended = true;
    await p.sample();
    expect(p.index, 2);
    music.ended = true;
    await p.sample();
    expect(p.waiting, true);
    expect(p.playing, false);
    await p.startSection(PlaylistKind.post);
    expect(p.index, 3);
    expect(p.playing, true);
  });
  test(
    'global advance off overrides both automatic sections and looping',
    () async {
      p.configure(
        defaults
            .withValue(Pref.advance, false)
            .withValue(Pref.startWorkout, true),
      );
      for (int i = 0; i < 4; i++) {
        await p.toggle();
        expect(p.index, i);
        music.ended = true;
        await p.sample();
        expect(p.waiting, i < 3);
        expect(p.finished, i == 3);
        expect(music.playing, false);
      }
    },
  );
  test('empty workout skipped and unavailable section start ignored', () async {
    final shortened = RidePlayer(music, [fullQueue().first, fullQueue().last]);
    addTearDown(shortened.dispose);
    expect(shortened.nextSection, PlaylistKind.post);
    await shortened.startSection(PlaylistKind.workout);
    expect(music.calls, isEmpty);
    await shortened.startSection(PlaylistKind.post);
    expect(music.current, 'C1');
    expect(shortened.remaining, track('C1').song.duration);
  });
  test('preflight failures do not start audio and can be retried', () async {
    music.failLoad = true;
    await p.toggle();
    expect(music.calls, isEmpty);
    expect(p.error, contains('Track pre'));
    music.failLoad = false;
    await p.toggle();
    expect(p.playing, true);
    p.configure(defaults.withValue(Pref.awake, false));
    expect(music.awake, false);
  });
  test(
    'disconnected stays offline and silent rehearsal never acquires music',
    () async {
      p.configure(defaults.withValue(Pref.disconnected, true));
      await p.toggle();
      expect(p.error, contains('Reconnect'));
      final rehearsal = RidePlayer(
        music,
        fullQueue(),
        isSession: true,
        silent: true,
        preferences: defaults.withValue(Pref.disconnected, true),
        elapsed: () => time,
      );
      addTearDown(rehearsal.dispose);
      await rehearsal.toggle();
      time += const Duration(seconds: 11);
      await rehearsal.sample();
      expect(rehearsal.position, time);
      expect(music.calls, isEmpty);
    },
  );
  test('session end during transition cannot restart audio', () async {
    await p.toggle();
    final start = p.startSection(PlaylistKind.workout);
    final end = p.close();
    music.fade.complete();
    await Future.wait([start, end]);
    expect(p.playing, false);
    expect(music.calls, ['load pre', 'play', 'fade 3000', 'stop']);
  });
  test(
    'settings survive recreation, reject invalid values and reset without reconnecting',
    () async {
      SharedPreferences.setMockInitialValues({
        PreferenceStore.key: '{"fade":-5,"loopPre":"invalid"}',
      });
      final store = PreferenceStore();
      addTearDown(store.dispose);
      await store.ready;
      expect(store.current.get(Pref.fade), 3);
      expect(store.current.get(Pref.loopPre), true);
      await Future.wait([
        store.set(Pref.fade, 5),
        store.set(Pref.disconnected, true),
        store.set(Pref.cueSize, 1.4),
      ]);
      final restored = PreferenceStore();
      addTearDown(restored.dispose);
      await restored.ready;
      expect(restored.current.get(Pref.disconnected), true);
      expect(restored.current.get(Pref.fade), 5);
      expect(restored.current.get(Pref.cueSize), 1.4);
      await restored.reset();
      expect(restored.current.get(Pref.disconnected), true);
      expect(restored.current.get(Pref.fade), 3);
    },
  );
  test(
    'a stop failure keeps the session available for another attempt',
    () async {
      await p.toggle();
      music.failStop = true;
      expect(await p.close(), false);
      expect(p.error, contains('End class'));
      music.failStop = false;
      expect(await p.close(), true);
      expect(music.playing, false);
    },
  );
  test(
    'a manual transition wins over an end event during the last second',
    () async {
      await p.toggle();
      music.seconds = 239;
      await p.sample();
      final start = p.startSection(PlaylistKind.workout);
      music.ended = true;
      music.seconds = 240;
      await p.sample();
      expect(p.position.inSeconds, 240);
      expect(music.calls.last, 'fade 1000');
      music.fade.complete();
      await start;
      expect(p.kind, PlaylistKind.workout);
      expect(music.calls.where((call) => call == 'load A1'), hasLength(1));
    },
  );
  test(
    'sample cleanup preserves edited rides and clearing the library leaves preferences intact',
    () async {
      final demo = sampleRide();
      final edited = demo.replaceEntry(demo.entries.first.withCues([]));
      final editedCopy = edited.duplicate(edited.name);
      expect(isSampleRide(edited), isFalse);
      expect(isSampleRide(editedCopy), isFalse);
      final db = LocalStorageService();
      SharedPreferences.setMockInitialValues({
        LocalStorageService.key: encodeLibrary([demo, editedCopy, ride('1')]),
        'classes': '[]',
        'songs': '{}',
        'cues': '{}',
        PreferenceStore.key: '{"disconnected":true}',
      });
      final repo = ClassRepo(db);
      addTearDown(repo.dispose);
      await repo.ready;
      await repo.deleteMany(
        (await db.load()).where(isSampleRide).map((r) => r.id).toSet(),
      );
      expect((await db.load()).map((r) => r.id), [editedCopy.id, '1']);
      await repo.clearLibrary();
      expect(await db.load(), isEmpty);
      final saved = await SharedPreferences.getInstance();
      for (final key in ['classes', 'songs', 'cues']) {
        expect(saved.containsKey(key), false);
      }
      expect(saved.getString(PreferenceStore.key), '{"disconnected":true}');
    },
  );
}
