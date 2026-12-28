import 'dart:async';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/music/connectors/library_connection.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/services/class_focus.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fixtures.dart';
import 'widget_helpers.dart';

class _Native extends FakeMusic implements QueueAudio {
  @override
  bool get supportsQueue => true;
  List<String> ids = [];
  int first = -1;
  int? repeatFrom;
  bool get loop => repeatFrom == 0;
  bool failRepeat = false;
  bool failStop = false;
  // Simulate a stale status read without actually stopping the transport.
  bool reportsPaused = false;

  @override
  Future<void> stop() async {
    if (failStop) throw StateError('Stop failed');
    await super.stop();
  }

  @override
  Future<void> disableRepeat() async {
    if (failRepeat) throw const LibraryIssue('bridge');
    repeatFrom = null;
    calls.add('repeat off');
  }

  @override
  Future<void> loadQueue(
    List<Entry> tracks, {
    required int start,
    int? repeatFrom,
    required bool inClass,
  }) async {
    expect(inClass, true);
    ids = tracks.map((e) => e.song.id).toList();
    first = start;
    this.repeatFrom = repeatFrom;
    current = ids[first];
    ended = false;
    calls.add('queue $current');
  }

  int reads = 0;
  @override
  Future<PositionSample> position() async {
    reads++;
    if (delay != null) return delay!.future;
    return (
      occurrence: current,
      playing: playing && !reportsPaused,
      ended: ended,
      position: Duration(seconds: seconds),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const defaults = Preferences();
  final through = defaults.withValue(Pref.startWorkout, true);
  final withFocus = defaults.withValue(Pref.classFocus, true);
  testWidgets(
    'Focus instructions stay collapsed and the warning precedes opt-in',
    (t) async {
      await launch(t, size: const Size(320, 568));
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await tap(t, 'Playback');
      await tap(t, 'Set up Class Focus');
      expect(find.text('What can still interrupt?'), findsOneWidget);
      expect(find.textContaining('Emergency Bypass'), findsOneWidget);
      await tap(t, 'Set up Class Focus');
      expect(find.text('What can still interrupt?'), findsNothing);
      await tap(t, 'Run Class Focus shortcut');
      expect(find.textContaining('critical alerts'), findsOneWidget);
      await tap(t, 'Enable');
      final store = PreferenceStore();
      addTearDown(store.dispose);
      await store.ready;
      final prefs = store.current;
      expect(prefs.get(Pref.classFocus), isTrue);
      expect(prefs.get(Pref.background), isTrue);
    },
  );

  group('Queue', () {
    late Duration elapsed;
    late _Native music;
    late RidePlayer player;
    late List<QueuedTrack> queue;

    RidePlayer make(
      Preferences prefs, {
      Future<bool> Function(Duration)? focus,
      bool silent = false,
      bool session = true,
    }) => RidePlayer(
      LibraryConnection(music, !prefs.get(Pref.disconnected)),
      queue,
      isSession: session,
      preferences: prefs,
      elapsed: () => elapsed,
      wallClock: () => DateTime(2026, 1, 1, 8).add(elapsed),
      requestFocus: focus,
      silent: silent,
    );

    setUp(() {
      music = _Native();
      elapsed = Duration.zero;
      queue = [
        for (final name in ['pre1', 'pre2'])
          (kind: PlaylistKind.pre, entry: track(name)),
        ...buildQueue(ride('1')),
      ];
    });
    tearDown(() => player.dispose());

    test(
      'a stale startup status cannot strand a playing song or its cues',
      () async {
        player = make(defaults);
        music.seconds = 0;
        await player.toggle();
        music.reportsPaused = true;
        for (final ms in [250, 500, 750]) {
          elapsed = Duration(milliseconds: ms);
          await player.sample();
          expect(music.playing, isTrue);
          expect(player.error, isNull);
          expect(player.playing, isTrue);
          expect(music.awake, isTrue);
        }
        music.reportsPaused = false;
        music.seconds = 1;
        elapsed = const Duration(seconds: 1);
        await player.sample();
        expect(player.position, elapsed);
        music.seconds = 45;
        elapsed = const Duration(seconds: 45);
        await player.sample();
        expect(player.cues.current, cue);
        expect(player.sectionElapsed, elapsed);
        expect(music.calls, ['queue pre1', 'play']);
      },
    );

    test(
      'a single paused reading cannot rewind a cue after playback is confirmed',
      () async {
        player = make(defaults);
        await player.toggle();
        music.seconds = 45;
        elapsed = const Duration(seconds: 45);
        await player.sample();
        music.reportsPaused = true;
        music.seconds = 0;
        elapsed += const Duration(milliseconds: 250);
        await player.sample();
        expect(player.cues.current, cue);
        expect(player.playing, isTrue);
        music.reportsPaused = false;
        music.seconds = 46;
        elapsed = const Duration(seconds: 46);
        await player.sample();
        expect(player.position, elapsed);
        expect(player.error, isNull);
        expect(music.calls, ['queue pre1', 'play']);
      },
    );

    test(
      'an actual pause after startup is confirmed without restarting audio',
      () async {
        player = make(defaults);
        music.seconds = 0;
        await player.toggle();
        music.playing = false;
        for (var i = 1; i <= 8; i++) {
          elapsed = Duration(milliseconds: i * 250);
          await player.sample();
        }
        expect(player.playing, isFalse);
        expect(player.error, contains('Playback paused'));
        expect(player.sectionElapsed, Duration.zero);
        expect(music.awake, isFalse);
        expect(music.calls, ['queue pre1', 'play']);
      },
    );

    test(
      'Pause and End still work while the first status is uncertain',
      () async {
        player = make(defaults);
        music.seconds = 0;
        await player.toggle();
        music.reportsPaused = true;
        elapsed = const Duration(milliseconds: 250);
        await player.sample();
        await player.toggle();
        expect(player.playing, isFalse);
        expect(player.error, isNull);
        expect(music.playing, isFalse);
        await player.toggle();
        await player.sample();
        expect(await player.close(), isTrue);
        expect(music.calls, ['queue pre1', 'play', 'pause', 'play', 'stop']);
      },
    );

    testWidgets('a delayed start rejoins on its own without replay or seek', (
      t,
    ) async {
      player = make(defaults);
      music.seconds = 0;
      music.reportsPaused = true;
      await player.toggle();
      elapsed = const Duration(milliseconds: 250);
      await t.pump(elapsed);
      elapsed = const Duration(seconds: 2);
      await t.pump(const Duration(milliseconds: 1750));
      expect(player.playing, isFalse);
      expect(player.error, contains('Playback paused'));
      expect(music.playing, isTrue);

      music.seconds = 3;
      music.reportsPaused = false;
      elapsed = const Duration(seconds: 3);
      await t.pump(const Duration(seconds: 1));
      expect(player.playing, isTrue);
      expect(player.error, isNull);
      expect(player.position, elapsed);
      expect(player.sectionElapsed, elapsed);
      expect(music.awake, isTrue);
      music.seconds = 4;
      elapsed = const Duration(seconds: 4);
      await t.pump(const Duration(milliseconds: 250));
      expect(player.position, elapsed);
      expect(music.calls, ['queue pre1', 'play']);
      await player.close();
    });

    testWidgets(
      'a pause check cannot advance an ended queue or outlive End class',
      (t) async {
        player = make(defaults);
        music.seconds = 0;
        await player.toggle();
        music.playing = false;
        elapsed = const Duration(seconds: 2);
        await t.pump(const Duration(milliseconds: 500));
        expect(player.playing, isFalse);
        music.ended = true;
        await t.pump(const Duration(seconds: 1));
        expect(music.calls, ['queue pre1', 'play']);
        expect(await player.close(), isTrue);
        await t.pump(const Duration(seconds: 6));
        expect(player.playing, isFalse);
        expect(music.calls, ['queue pre1', 'play', 'stop']);
      },
    );

    testWidgets(
      'a sustained external pause freezes the clock and checks eventually stop',
      (t) async {
        player = make(defaults);
        music.seconds = 0;
        await player.toggle();
        elapsed = const Duration(seconds: 1);
        music.seconds = 1;
        await t.pump(elapsed);
        music.playing = false;
        elapsed += const Duration(milliseconds: 250);
        await t.pump(const Duration(milliseconds: 250));
        expect(player.playing, isTrue);
        elapsed += const Duration(milliseconds: 250);
        await t.pump(const Duration(milliseconds: 250));
        expect(player.playing, isFalse);
        expect(player.sectionElapsed, const Duration(seconds: 1));
        final before = music.reads;
        await t.pump(const Duration(seconds: 10));
        expect(music.reads - before, 5);
        expect(player.playing, isFalse);
        expect(music.calls, ['queue pre1', 'play']);
        await player.close();
      },
    );

    testWidgets(
      'a delayed status cannot rejoin after selecting a different song',
      (t) async {
        player = make(defaults);
        music.seconds = 0;
        await player.toggle();
        music.playing = false;
        elapsed = const Duration(seconds: 2);
        await t.pump(const Duration(milliseconds: 500));
        expect(player.playing, isFalse);
        final pending = Completer<PositionSample>();
        music.delay = pending;
        await t.pump(const Duration(seconds: 1));
        await player.select(2);
        pending.complete((
          occurrence: 'pre1',
          position: const Duration(seconds: 3),
          playing: true,
          ended: false,
        ));
        await t.pump();
        expect(player.index, 2);
        expect(player.playing, isFalse);
        expect(player.position, Duration.zero);
        expect(music.calls, ['queue pre1', 'play', 'stop']);
        await player.close();
      },
    );

    test('resume cannot rejoin a queue awaiting a stop retry', () async {
      player = make(defaults);
      await player.toggle();
      music.failStop = true;
      expect(await player.close(), isFalse);
      expect(music.playing, isTrue);
      player.enterBackground();
      await player.sample(resume: true);
      expect(player.playing, isFalse);
      expect(player.error, contains('End class'));
      music.failStop = false;
      expect(await player.close(), isTrue);
      expect(music.playing, isFalse);
    });

    test('single pre track counts wraps across a background gap', () async {
      queue.removeAt(1);
      player = make(defaults);
      await player.toggle();
      elapsed = const Duration(seconds: 230);
      music.seconds = 230;
      await player.sample();
      player.enterBackground();
      elapsed = const Duration(seconds: 250);
      music.seconds = 10;
      await player.sample(resume: true);
      expect(player.position.inSeconds, 10);
      expect(player.sectionElapsed.inSeconds, 250);
      player.enterBackground();
      elapsed += const Duration(seconds: 480);
      await player.sample(resume: true);
      expect(player.sectionElapsed.inSeconds, 730);
    });

    test('a manual cooldown gate records completion before resume', () async {
      player = make(defaults.withValue(Pref.startPost, false));
      await player.select(2, continuePlaying: true);
      player.enterBackground();
      elapsed = const Duration(minutes: 11);
      music.current = 'B1';
      music.seconds = 240;
      music.ended = true;
      music.playing = false;
      await player.sample(resume: true);
      expect(player.waiting, isTrue);
      expect(player.sectionElapsed.inMinutes, 8);
      expect(player.workoutEnd, DateTime(2026, 1, 1, 8, 8));
      await player.toggle();
      expect(player.workoutEnd, DateTime(2026, 1, 1, 8, 8));
    });

    test(
      'locked phone pause does not add idle minutes to the workout',
      () async {
        player = make(defaults);
        await player.select(2, continuePlaying: true);
        elapsed = const Duration(seconds: 5);
        music.seconds = 5;
        await player.sample();
        player.enterBackground();
        music.seconds = 18;
        music.playing = false;
        elapsed = const Duration(minutes: 6);
        await player.sample();
        expect(player.position.inSeconds, 5);
        await player.sample(resume: true);
        expect(player.sectionElapsed.inSeconds, 18);
        expect(player.playing, isFalse);
        expect(player.position.inSeconds, 18);
        music.playing = true;
        await player.sample(resume: true);
        expect(player.playing, isTrue);
        expect(player.error, isNull);
      },
    );

    test(
      'jump into a pre-workout loop retains its beginning and does not queue workout',
      () async {
        player = make(defaults);
        await player.select(1, continuePlaying: true);
        expect(music.ids, ['pre1', 'pre2']);
        expect(music.loop, isTrue);
        expect(music.first, 1);
        music.current = 'pre1';
        await player.sample();
        expect(player.index, 0);
        expect(music.calls, ['queue pre2', 'play']);
        await player.startWorkout();
        expect(music.repeatFrom, 2);
        expect(music.loop, isFalse);
        expect(music.ids, ['A1', 'B1', 'C1']);
        expect(music.calls, ['queue pre2', 'play', 'stop', 'queue A1', 'play']);
      },
    );

    test(
      'turning off a live loop keeps position and waits at the gate',
      () async {
        player = make(defaults);
        await player.toggle();
        music.seconds = 42;
        await player.sample();
        expect(player.repeats(PlaylistKind.pre), isTrue);
        music.failRepeat = true;
        expect(await player.turnOffRepeat(PlaylistKind.pre), isFalse);
        expect(player.repeats(PlaylistKind.pre), isTrue);
        expect(music.playing, isTrue);
        music.failRepeat = false;
        expect(await player.turnOffRepeat(PlaylistKind.pre), isTrue);
        expect(player.repeats(PlaylistKind.pre), isFalse);
        expect(player.position.inSeconds, 42);
        expect(music.loop, isFalse);
        expect(music.calls, ['queue pre1', 'play', 'repeat off']);
        music.current = 'pre2';
        music.ended = true;
        music.playing = false;
        await player.sample();
        expect(player.waiting, isTrue);
        await player.toggle();
        expect(music.current, 'A1');
      },
    );

    test(
      'Start Workout loads the workout once and respects a manual cooldown gate',
      () async {
        player = make(defaults.withValue(Pref.startPost, false));
        await player.toggle();
        elapsed = const Duration(seconds: 42);
        await player.sample();
        await player.startWorkout();
        expect(music.repeatFrom, isNull);
        expect(music.ids, ['A1', 'B1']);
        expect(music.calls, ['queue pre1', 'play', 'stop', 'queue A1', 'play']);
        expect(player.kind, PlaylistKind.workout);
        expect(player.sectionElapsed, Duration.zero);
        expect(player.playing, isTrue);
        music.current = 'B1';
        music.seconds = 9;
        elapsed += const Duration(seconds: 249);
        await player.sample();
        expect(player.index, 3);
        expect(player.position.inSeconds, 9);
        expect(player.sectionElapsed.inSeconds, 249);
      },
    );

    test(
      'manual cooldown starts repeat from the beginning even on the second song',
      () async {
        queue.add((kind: PlaylistKind.post, entry: track('C2')));
        player = make(defaults.withValue(Pref.startPost, false));
        await player.select(5, continuePlaying: true);
        expect(music.ids, ['C1', 'C2']);
        expect(music.loop, isTrue);
        expect(music.first, 1);
        expect(player.nextIndex, 4);
        music.current = 'C1';
        elapsed = const Duration(seconds: 245);
        music.seconds = 5;
        await player.sample();
        expect(player.index, 4);
        expect(player.sectionElapsed.inSeconds, 245);
        expect(await player.turnOffRepeat(PlaylistKind.post), isTrue);
        expect(player.position.inSeconds, 5);
        expect(music.calls, ['queue C2', 'play', 'repeat off']);
        expect(player.repeats(PlaylistKind.pre), isTrue);
      },
    );

    test(
      'background cooldown passes exclude the workout from the loop and freeze its end',
      () async {
        player = make(through);
        await player.toggle();
        expect(music.repeatFrom, 4);
        player.enterBackground();
        elapsed = const Duration(seconds: 1450);
        music.current = 'C1';
        music.seconds = 10;
        await player.sample(resume: true);
        expect(player.index, 4);
        expect(player.sectionElapsed.inSeconds, 490);
        expect(player.sectionRemaining.inSeconds, 230);
        expect(player.workoutEnd, DateTime(2026, 1, 1, 8, 16));
        player.enterBackground();
        elapsed += const Duration(seconds: 480);
        await player.sample(resume: true);
        expect(player.sectionElapsed.inSeconds, 970);
        expect(player.workoutEnd, DateTime(2026, 1, 1, 8, 16));
        expect(music.calls, ['queue pre1', 'play']);
      },
    );

    test(
      'turning off future cooldown repeat leaves a live pre loop alone',
      () async {
        player = make(defaults);
        await player.toggle();
        expect(await player.turnOffRepeat(PlaylistKind.post), isTrue);
        expect(music.loop, isTrue);
        expect(music.calls, ['queue pre1', 'play']);
        await player.startWorkout();
        expect(music.repeatFrom, isNull);
        expect(music.ids, ['A1', 'B1', 'C1']);
      },
    );

    test(
      'an armed cooldown loop can be cancelled before workout finishes',
      () async {
        player = make(defaults);
        await player.select(2, continuePlaying: true);
        expect(music.repeatFrom, 2);
        expect(await player.turnOffRepeat(PlaylistKind.post), isTrue);
        expect(music.repeatFrom, isNull);
        expect(music.calls, ['queue A1', 'play', 'repeat off']);
        expect(music.current, 'A1');
      },
    );

    test(
      'rejoin the actual cue after multiple automatic background changes',
      () async {
        player = make(through.withValue(Pref.loopPost, false));
        await player.toggle();
        expect(music.repeatFrom, isNull);
        expect(music.ids, ['pre1', 'pre2', 'A1', 'B1', 'C1']);
        elapsed = const Duration(seconds: 770);
        music.current = 'B1';
        music.seconds = 50;
        await player.sample(resume: true);
        expect(player.index, 3);
        expect(player.cues.current?.title, 'Climb');
        expect(player.sectionElapsed.inSeconds, 290);
        expect(player.sectionRemaining.inSeconds, 190);
        expect(player.workoutEnd, DateTime(2026, 1, 1, 8, 16));
        elapsed = const Duration(seconds: 1020);
        music.current = 'C1';
        music.seconds = 60;
        await player.sample(resume: true);
        expect(player.index, 4);
        expect(player.sectionElapsed.inSeconds, 60);
        expect(player.sectionRemaining.inSeconds, 180);
        expect(player.workoutEnd, DateTime(2026, 1, 1, 8, 16));
        expect(player.workoutEnded, isTrue);
        expect(music.calls, ['queue pre1', 'play']);
        music.ended = true;
        music.playing = false;
        music.seconds = 240;
        await player.sample();
        expect(player.finished, true);
        expect(music.calls.last, 'stop');
      },
    );

    test(
      'repeated songs have independent queue occurrences and themes',
      () async {
        final original = queue[2].entry;
        final opening = cue.copyWith(
          id: 'opening',
          title: 'Recover',
          offset: Duration.zero,
        );
        final repeat = original.duplicate().withTheme('Again').withCues([
          opening,
        ]);
        queue[3] = (kind: PlaylistKind.workout, entry: repeat);
        player = make(defaults);
        await player.select(2, continuePlaying: true);
        await player.seek(const Duration(seconds: 44));
        expect(player.cues.next, cue);
        expect(player.cues.remaining, const Duration(seconds: 1));
        music.seconds = 45;
        await player.sample();
        expect(player.cues.current, cue);
        music.current = repeat.song.id;
        music.seconds = 0;
        await player.sample();
        expect(player.position, Duration.zero);
        expect(player.cues.current, opening);
        expect(player.cues.next, isNull);
        expect(player.entry.theme, 'Again');
        expect(player.index, 3);
        music.current = 'unrecognized';
        await player.sample();
        expect(player.playing, isFalse);
        expect(player.error, contains('changed'));
      },
    );

    test(
      'manual boundaries exclude later tracks and wait at the correct song',
      () async {
        player = make(through.withValue(Pref.startPost, false));
        await player.toggle();
        expect(music.ids.last, 'B1');
        music.current = 'B1';
        music.seconds = 240;
        music.ended = true;
        music.playing = false;
        await player.sample(resume: true);
        expect(player.waiting, isTrue);
        expect(player.index, 3);
        await player.toggle();
        expect(music.ids, ['C1']);
      },
    );

    test(
      'advance off queues a single song, even during a pre-workout loop',
      () async {
        player = make(defaults.withValue(Pref.advance, false));
        await player.toggle();
        expect(music.ids, ['pre1']);
        expect(music.loop, isFalse);
      },
    );

    test(
      'a partial cooldown queue returns to its silent first track',
      () async {
        final silent = track(
          'intro',
        ).song.copyWith(source: 'demo', appleMusicId: null);
        queue.insert(4, (kind: PlaylistKind.post, entry: Entry(silent)));
        player = make(defaults);
        await player.select(5, continuePlaying: true);
        expect(music.ids, ['C1']);
        expect(music.repeatFrom, isNull);
        expect(player.nextIndex, 4);
        music.ended = true;
        music.playing = false;
        music.seconds = 240;
        await player.sample();
        expect(player.index, 4);
        expect(player.playing && player.demo, isTrue);
        expect(music.calls, ['queue C1', 'play', 'stop']);
      },
    );

    test(
      'silent entries split native runs without forwarding placeholder IDs',
      () async {
        final song = track(
          'silent',
        ).song.copyWith(source: 'demo', appleMusicId: null);
        queue[3] = (kind: PlaylistKind.workout, entry: Entry(song));
        player = make(through);
        await player.toggle();
        expect(music.ids, ['pre1', 'pre2', 'A1']);
        music.current = 'A1';
        music.ended = true;
        music.seconds = 240;
        await player.sample();
        expect(player.index, 3);
        expect(player.playing && player.demo, true);
      },
    );

    test(
      'a call pauses the class without falsely completing it or forcing a restart',
      () async {
        player = make(through);
        await player.toggle();
        music.current = 'A1';
        music.playing = false;
        music.seconds = 79;
        await player.sample(resume: true);
        expect(player.index, 2);
        expect(player.playing, false);
        expect(player.position.inSeconds, 79);
        expect(player.finished, false);
        music.playing = true;
        music.seconds = 84;
        await player.sample(resume: true);
        expect(player.playing, true);
        expect(player.position.inSeconds, 84);
        expect(music.calls, ['queue pre1', 'play']);
      },
    );

    test(
      'Focus is opt-in and blocks the first Play until the shortcut returns',
      () async {
        var count = 0;
        final response = Completer<bool>();
        player = make(
          withFocus,
          focus: (remaining) async {
            count++;
            expect(remaining.inMinutes, 20);
            return response.future;
          },
        );
        final start = player.toggle();
        await Future<void>.delayed(Duration.zero);
        expect(player.busy, isTrue);
        player.enterBackground();
        await player.sample(resume: true);
        expect(music.calls, isEmpty);
        response.complete(true);
        await start;
        await player.toggle();
        await player.toggle();
        await player.startWorkout();
        expect(count, 1);
        expect(player.playing, isTrue);
      },
    );

    test(
      'failed shortcut requires an explicit manual start without launching again',
      () async {
        var count = 0;
        player = make(
          withFocus,
          focus: (_) async {
            count++;
            return false;
          },
        );
        await player.toggle();
        expect(player.error, contains('Control Center'));
        expect(music.calls, isEmpty);
        expect(player.busy, isFalse);
        await player.toggle();
        expect(count, 1);
        expect(player.playing, true);
      },
    );

    test(
      'Focus skips silent rehearsal, failed music checks, and editor previews',
      () async {
        Future<bool> unexpected(Duration _) async =>
            fail('Unexpected Focus request');
        player = make(withFocus, silent: true, focus: unexpected);
        await player.toggle();
        expect(player.playing, true);
        player.dispose();
        player = make(withFocus, focus: unexpected);
        music.failLoad = true;
        await player.toggle();
        expect(player.playing, false);
        expect(player.error, isNotNull);
        player.dispose();
        music.failLoad = false;
        player = make(withFocus, session: false, focus: unexpected);
        await player.toggle();
        expect(player.playing, true);
      },
    );

    test(
      'the shortcut receives rounded minutes plus buffer and no class details',
      () async {
        player = make(defaults);
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(ClassFocus.channel, (call) async {
          expect(call.method, 'run');
          expect(call.arguments, {'minutes': 26});
          return true;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(ClassFocus.channel, null),
        );
        expect(
          await ClassFocus.start(const Duration(minutes: 15, seconds: 1)),
          true,
        );
        messenger.setMockMethodCallHandler(
          ClassFocus.channel,
          (_) async => throw PlatformException(code: 'cancel'),
        );
        expect(await ClassFocus.run(1), false);
      },
    );
  });
}
