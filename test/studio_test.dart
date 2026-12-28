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

class LocalMusic extends FakeMusic {
  bool failStop = false;
  @override
  Future<void> stop() async {
    if (failStop) throw StateError('Stop failed');
    await super.stop();
  }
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
      await p.startWorkout();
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
      expect(p.sectionElapsed, Duration.zero);
    },
  );
  test(
    'Start Workout is exclusive and the section clock ignores pauses and seeks',
    () async {
      await p.toggle();
      time += const Duration(seconds: 61);
      final start = p.startWorkout();
      expect(p.startingWorkout, isTrue);
      await p.startWorkout();
      await p.select(3);
      await p.sample();
      await start;
      expect(p.playing, true);
      expect(p.index, 1);
      expect(p.sectionElapsed, Duration.zero);
      expect(music.calls, ['load pre', 'play', 'stop', 'load A1', 'play']);
      time += const Duration(seconds: 8);
      await p.seek(const Duration(seconds: 100));
      await p.toggle();
      time += const Duration(minutes: 2);
      expect(p.sectionElapsed.inSeconds, 8);
      await p.toggle();
      time += const Duration(seconds: 10);
      expect(p.sectionElapsed.inSeconds, 18);
      await p.select(3, continuePlaying: true);
      expect(p.sectionElapsed, Duration.zero);
      time += const Duration(seconds: 20);
      expect(p.sectionElapsed.inSeconds, 20);
      expect(music.current, 'C1');
    },
  );
  test(
    'the projected finish follows workout music only and freezes through cooldown',
    () async {
      final start = DateTime(2026, 1, 1, 9);
      final player = RidePlayer(
        music,
        fullQueue(),
        isSession: true,
        elapsed: () => time,
        wallClock: () => start.add(time),
      );
      addTearDown(player.dispose);
      await player.toggle();
      time += const Duration(minutes: 1);
      music.seconds = 60;
      await player.sample();
      expect(player.sectionElapsed.inSeconds, 60);
      expect(player.sectionRemaining.inSeconds, 180);
      expect(player.remaining.inSeconds, 900);
      expect(player.workoutEnd, DateTime(2026, 1, 1, 9, 9));

      await player.startWorkout();
      expect(player.sectionElapsed, Duration.zero);
      expect(player.sectionRemaining.inSeconds, 480);
      time += const Duration(seconds: 20);
      music.seconds = 20;
      await player.toggle();
      time += const Duration(minutes: 1);
      expect(player.sectionElapsed.inSeconds, 20);
      expect(player.sectionRemaining.inSeconds, 460);
      expect(player.workoutEnd, DateTime(2026, 1, 1, 9, 10));

      await player.toggle();
      await player.seek(const Duration(seconds: 80));
      expect(player.sectionElapsed.inSeconds, 20);
      expect(player.sectionRemaining.inSeconds, 400);
      expect(player.workoutEnd, DateTime(2026, 1, 1, 9, 9));
      await player.select(2, continuePlaying: true);
      expect(player.sectionElapsed.inSeconds, 20);
      expect(player.sectionRemaining.inSeconds, 240);
      await player.select(3, continuePlaying: true);
      final finished = start.add(time);
      expect(player.workoutEnded, isTrue);
      expect(player.workoutEnd, finished);
      expect(player.sectionElapsed, Duration.zero);
      time += const Duration(minutes: 1);
      music.seconds = 60;
      await player.sample();
      expect(player.sectionElapsed.inSeconds, 60);
      expect(player.sectionRemaining.inSeconds, 180);
      expect(player.workoutEnd, finished);

      await player.select(2, continuePlaying: true);
      expect(player.workoutEnded, isFalse);
      expect(player.sectionElapsed, Duration.zero);
      expect(player.sectionRemaining.inSeconds, 240);
      expect(
        player.workoutEnd,
        start.add(time).add(const Duration(minutes: 4)),
      );
    },
  );

  test('only cooldown wraps and the workout end stays frozen', () async {
    final queue = [
      ...fullQueue(),
      (kind: PlaylistKind.post, entry: track('C2')),
    ];
    final player = RidePlayer(
      music,
      queue,
      isSession: true,
      elapsed: () => time,
      wallClock: () => DateTime(2026, 1, 1, 9).add(time),
    );
    addTearDown(player.dispose);
    await player.select(2, continuePlaying: true);
    time += const Duration(minutes: 4);
    music.ended = true;
    await player.sample();
    final finished = player.workoutEnd;
    expect(finished, DateTime(2026, 1, 1, 9, 4));
    for (final song in ['C1', 'C2', 'C1', 'C2']) {
      expect(music.current, song);
      expect(player.workoutEnd, finished);
      expect(player.nextIndex, song == 'C1' ? 4 : 3);
      time += const Duration(minutes: 4);
      music.ended = true;
      await player.sample();
    }
    expect(player.sectionElapsed.inMinutes, 16);
    expect(player.sectionRemaining.inMinutes, 8);
    expect(await player.turnOffRepeat(PlaylistKind.post), isTrue);
    expect(player.repeats(PlaylistKind.pre), isTrue);
    expect(music.playing, isTrue);
    for (final song in ['C1', 'C2']) {
      expect(music.current, song);
      music.ended = true;
      await player.sample();
    }
    expect(player.finished, isTrue);
    expect(player.workoutEnd, finished);
  });

  test('the end stamp is captured before a manual cooldown wait', () async {
    final start = DateTime(2026, 1, 1, 9);
    final player = RidePlayer(
      music,
      fullQueue(),
      elapsed: () => time,
      wallClock: () => start.add(time),
      preferences: defaults.withValue(Pref.startPost, false),
    );
    addTearDown(player.dispose);
    await player.select(2, continuePlaying: true);
    time += const Duration(minutes: 4);
    music.ended = true;
    await player.sample();
    final end = start.add(time);
    expect(player.waiting, isTrue);
    expect(player.sectionRemaining, Duration.zero);
    expect(player.workoutEnd, end);
    time += const Duration(minutes: 3);
    await player.toggle();
    expect(player.kind, PlaylistKind.post);
    expect(player.workoutEnd, end);
  });

  test('both gates can wait, and Continue starts at the next song', () async {
    p.configure(
      defaults.withValue(Pref.loopPre, false).withValue(Pref.startPost, false),
    );
    await p.toggle();
    music.ended = true;
    await p.sample();
    expect(p.waiting, true);
    expect(p.hasStarted, isTrue);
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
    await p.toggle();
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
    expect(shortened.workoutEnd, isNull);
    expect(shortened.showWorkoutStart, isFalse);
    await shortened.startWorkout();
    expect(music.calls, isEmpty);
    await shortened.select(1, continuePlaying: true);
    expect(music.current, 'C1');
    expect(shortened.workoutEnd, isNull);
    expect(shortened.remaining, track('C1').song.duration);
  });
  test(
    'a quick Play tap shares one in-flight check across the class',
    () async {
      music.granted = true;
      final gate = music.availabilityDelay = Completer<void>();
      final check = p.checkBeforePlay();
      expect(p.checkingTracks, isTrue);
      expect(p.busy, isFalse);
      final play = p.toggle();
      await Future<void>.delayed(Duration.zero);
      expect(music.calls, isEmpty);
      expect(music.requests, 0);
      gate.complete();
      await Future.wait([check, play]);
      expect(music.checked, ['pre', 'A1', 'B1', 'C1']);
      expect(music.calls, ['load pre', 'play']);
      expect(p.checkingTracks, isFalse);
    },
  );

  test(
    'closing a class stops a pending check after its current request',
    () async {
      music.granted = true;
      final gate = music.availabilityDelay = Completer<void>();
      final check = p.checkBeforePlay();
      await Future<void>.delayed(Duration.zero);
      expect(music.checked, ['pre']);
      expect(await p.close(), isTrue);
      gate.complete();
      await check;
      expect(music.checked, ['pre']);
      expect(p.trackProblems, isEmpty);
      expect(music.calls, isEmpty);
    },
  );

  test('a check never asks for permission or starts audio', () async {
    await p.checkBeforePlay();
    expect(music.requests, 0);
    expect(music.checked, isEmpty);
    expect(p.error, contains('Tap Play'));
    await p.startWorkout();
    expect(music.calls, isEmpty);
    await p.toggle();
    expect(p.error, isNull);
    expect(music.playing, isTrue);
    await p.toggle();
    await p.startWorkout();
    expect(music.playing, isFalse);
    expect(p.index, 0);
  });

  test(
    'the disabled check leaves playback manual and skips availability',
    () async {
      p.configure(defaults.withValue(Pref.preflight, false));
      await p.checkBeforePlay();
      expect(music.calls, isEmpty);
      await p.toggle();
      expect(music.checked, isEmpty);
      expect(music.current, 'pre');
    },
  );

  test('preflight failures do not start audio and can be retried', () async {
    music.failLoad = true;
    await p.toggle();
    expect(music.calls, isEmpty);
    expect(p.error, contains('Track pre'));
    expect(p.hasStarted, isFalse);
    music.failLoad = false;
    await p.toggle();
    expect(p.hasStarted, isTrue);
    expect(p.playing, true);
    p.configure(defaults.withValue(Pref.awake, false));
    expect(music.awake, false);
  });
  test(
    'disconnected stays offline and silent rehearsal never acquires music',
    () async {
      p.configure(defaults.withValue(Pref.disconnected, true));
      await p.toggle();
      expect(p.error, contains('Connect your library'));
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
    final start = p.startWorkout();
    final end = p.close();
    await Future.wait([start, end]);
    expect(p.playing, false);
    expect(music.calls, ['load pre', 'play', 'stop']);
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
      expect(store.current.get(Pref.loopPost), true);
      expect(store.current.get(Pref.loopPre), true);
      await Future.wait([
        store.set(Pref.loopPost, false),
        store.set(Pref.disconnected, true),
        store.set(Pref.cueSize, 1.4),
      ]);
      final restored = PreferenceStore();
      addTearDown(restored.dispose);
      await restored.ready;
      expect(restored.current.get(Pref.disconnected), true);
      expect(restored.current.get(Pref.loopPost), false);
      expect(restored.current.get(Pref.cueSize), 1.4);
      await restored.reset();
      expect(restored.current.get(Pref.disconnected), true);
      expect(restored.current.get(Pref.loopPost), true);
    },
  );
  test(
    'losing the clock and stop does not release an audible transport',
    () async {
      await p.toggle();
      music.failStop = true;
      music.delay = Completer<PositionSample>();
      final read = p.sample();
      music.delay!.completeError(StateError('Lost clock'));
      await read;
      expect(music.playing, isTrue);
      expect(p.error, contains('End class'));
      expect(await p.close(), isFalse);
      music.failStop = false;
      expect(await p.close(), isTrue);
      expect(music.playing, isFalse);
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
      final start = p.startWorkout();
      music.ended = true;
      music.seconds = 240;
      await p.sample();
      await start;
      expect(p.position, Duration.zero);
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
