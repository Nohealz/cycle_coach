import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'fixtures.dart';

void main() {
  late FakeMusic music;
  late RidePlayer player;
  setUp(() {
    music = FakeMusic();
    player = RidePlayer(music, buildQueue(ride('1')));
  });
  tearDown(() => player.dispose());
  test(
    'clock follows full track, seeks, paused playback and ten second warning',
    () async {
      await player.toggle();
      expect(music.awake, isTrue);
      await player.sample();
      expect(player.cues.remaining, const Duration(seconds: 3));
      expect(player.cues.warnsWithin(10), isTrue);
      expect(player.cues.warnsWithin(2), isFalse);
      expect(player.cues.warnsWithin(3), isTrue);
      await player.seek(const Duration(seconds: 70));
      expect(player.cues.current?.title, 'Climb');
      await player.seek(const Duration(seconds: 10));
      expect(player.cues.warnsWithin(10), isFalse);
      await player.toggle();
      expect(music.playing, isFalse);
      expect(music.awake, isFalse);
    },
  );
  test(
    'rehearsal with cooldown repeat off stops and releases the screen',
    () async {
      final original = ride('full');
      final all = Ride(
        id: original.id,
        name: original.name,
        createdAt: original.createdAt,
        updatedAt: original.updatedAt,
        sections: {
          ...original.sections,
          PlaylistKind.pre: [track('intro')],
        },
      );
      final rehearsal = RidePlayer(
        music,
        buildQueue(all),
        preferences: const Preferences()
            .withValue(Pref.startWorkout, true)
            .withValue(Pref.loopPost, false),
      );
      addTearDown(rehearsal.dispose);
      await rehearsal.toggle();
      for (final entry in all.entries) {
        expect(music.current, entry.song.appleMusicId);
        expect(music.awake, true);
        music.ended = false;
        for (final at in [0, 35, 45, 89, 180, 239]) {
          music.seconds = at;
          await rehearsal.sample();
          expect(rehearsal.cues.current != null, at >= 45);
          expect(rehearsal.cues.warnsWithin(10), at >= 35 && at < 45);
        }
        music.ended = true;
        await rehearsal.sample();
      }
      expect(rehearsal.finished, true);
      expect(music.awake, false);
      expect(music.playing, false);
      expect(rehearsal.remaining, Duration.zero);
    },
  );
  test('section change stops old audio before switching track', () async {
    await player.toggle();
    await player.select(2);
    expect(music.calls, ['load A1', 'play', 'stop']);
    expect(player.kind, PlaylistKind.post);
    expect(player.position, Duration.zero);
    expect(music.playing, false);
  });
  test('end advances exactly once and replay starts from zero', () async {
    player.configure(const Preferences().withValue(Pref.loopPost, false));
    await player.toggle();
    for (final id in ['B1', 'C1']) {
      music.ended = true;
      await player.sample();
      expect(music.current, id);
      expect(player.playing, true);
    }
    music.ended = true;
    await player.sample();
    expect(player.finished, true);
    expect(music.playing, false);
    await player.toggle();
    expect(player.position, Duration.zero);
    expect(music.current, 'C1');
  });
  test('late samples from old tracks are dropped', () async {
    await player.toggle();
    music.delay = Completer();
    final sample = player.sample();
    await player.select(1);
    music.delay!.complete((
      position: const Duration(seconds: 95),
      playing: false,
      ended: true,
      occurrence: null,
    ));
    await sample;
    expect(player.position, Duration.zero);
    expect(player.index, 1);
    expect(player.playing, isFalse);
  });
  test('access denial, missing library items and retry', () async {
    music.denied = true;
    await player.toggle();
    expect(player.error, isNotNull);
    expect(player.playing, isFalse);
    expect(await checkTracks(ride('1').entries, music), hasLength(3));
    music.denied = false;
    music.failLoad = true;
    await player.toggle();
    expect(player.playing, isFalse);
    music.failLoad = false;
    await player.toggle();
    expect(player.playing, isTrue);
    expect(player.error, isNull);
    player.interrupt();
    await Future<void>.delayed(Duration.zero);
    expect(music.playing, false);
  });
}
