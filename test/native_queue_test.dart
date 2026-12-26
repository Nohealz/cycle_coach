import 'dart:async';
import 'package:cycle_coach/features/classes/domain/ride.dart';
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
  bool loop = false;
  bool allowTransition = false, failRepeat = false;
  Duration? fade;
  bool failStop = false;

  @override
  Future<void> stop() async {
    if (failStop) throw StateError('Stop failed');
    await super.stop();
  }

  @override
  Future<void> disableRepeat() async {
    if (failRepeat) throw const LibraryIssue('bridge');
    loop = false;
    calls.add('repeat off');
  }

  @override
  Future<bool> transitionToWorkout(
    List<Entry> tracks,
    Duration duration,
  ) async {
    fade = duration;
    if (!allowTransition) return false;
    loop = false;
    ids = tracks.map((e) => e.song.id).toList();
    current = ids.first;
    seconds = 0;
    calls.add('transition $current');
    return true;
  }

  @override
  Future<void> loadQueue(
    List<Entry> tracks, {
    required int start,
    required bool repeat,
    required bool inClass,
  }) async {
    expect(inClass, true);
    ids = tracks.map((e) => e.song.id).toList();
    first = start;
    loop = repeat;
    current = ids[first];
    ended = false;
    calls.add('queue $current');
  }

  @override
  Future<PositionSample> position() async => (
    occurrence: current,
    playing: playing,
    ended: ended,
    position: Duration(seconds: seconds),
  );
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
      music,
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
        expect(music.fade, const Duration(seconds: 3));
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
        expect(player.repeatsPre, isTrue);
        music.failRepeat = true;
        expect(await player.turnOffPreRepeat(), isFalse);
        expect(player.repeatsPre, isTrue);
        expect(music.playing, isTrue);
        music.failRepeat = false;
        expect(await player.turnOffPreRepeat(), isTrue);
        expect(player.repeatsPre, isFalse);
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
      'native transition respects the fade and cooldown gate without reloading',
      () async {
        player = make(
          defaults.withValue(Pref.fade, 5).withValue(Pref.startPost, false),
        );
        music.allowTransition = true;
        await player.toggle();
        elapsed = const Duration(seconds: 42);
        await player.sample();
        await player.startWorkout();
        expect(music.fade, const Duration(seconds: 5));
        expect(music.ids, ['A1', 'B1']);
        expect(music.calls, ['queue pre1', 'play', 'transition A1']);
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

    test('fade off uses a direct start and bypasses the transition', () async {
      player = make(defaults.withValue(Pref.fade, 0));
      music.allowTransition = true;
      await player.toggle();
      await player.startWorkout();
      expect(music.fade, isNull);
      expect(music.calls, ['queue pre1', 'play', 'stop', 'queue A1', 'play']);
    });

    test(
      'rejoin the actual cue after multiple automatic background changes',
      () async {
        player = make(through);
        await player.toggle();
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
        final repeat = original.duplicate().withTheme('Again');
        queue[3] = (kind: PlaylistKind.workout, entry: repeat);
        player = make(defaults);
        await player.select(2, continuePlaying: true);
        music.current = repeat.song.id;
        await player.sample();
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
