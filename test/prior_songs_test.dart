import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/features/classes/domain/prior_songs.dart';
import 'package:cycle_coach/shared/music/demo_tracks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fixtures.dart';

Ride plan(String name, List<Entry> tracks, {int day = 1}) => Ride(
  id: name,
  name: name,
  createdAt: DateTime(2025),
  updatedAt: DateTime(2025, 1, day),
  sections: {PlaylistKind.workout: tracks},
);
Entry version(String id, {String? rating = 'Clean', String? playlist}) => Entry(
  track('common').song,
  [cue],
  'Hills',
  MusicKitSelection(id, rating: rating, playlistId: playlist),
);

void main() {
  PriorSongs history(List<Ride> rides, {String? editing}) =>
      PriorSongs(rides, source: 'apple-ios', editing: editing);
  test(
    'one recording, many themes, merged copies, distinct edits and newest first',
    () {
      final e = version('a', playlist: 'different');
      final other = e.duplicate().withTheme('Sprint');
      final h = history([
        plan('First', [
          e,
          e.duplicate(),
          e.withCues([cue.copyWith(description: 'Timing')]),
          e.withCues([cue.copyWith(offset: Duration.zero)]),
          other,
        ]),
        plan('Last', [e.duplicate()], day: 3),
      ]);
      expect(h.search(''), hasLength(1));
      for (final term in ['common', 'test', 'sPrint', ' first ', 'Last']) {
        expect(h.search(term), hasLength(1));
      }
      expect(h.search('missing'), isEmpty);
      final blank = h.search('').single;
      expect(blank.cues, isEmpty);
      expect(blank.theme, isEmpty);
      expect(blank.song.id, isNot(e.song.id));
      final sets = h.matches(blank);
      expect(sets, hasLength(4));
      expect(sets.first.source, 'Last');
      expect(sets.first.classCount, 2);
      expect(sets.last.theme, 'Sprint');
      final selected = version('a', playlist: 'new').duplicate();
      final pasted = sets.last.applyTo(selected);
      expect(pasted.song, selected.song);
      expect(pasted.recording?.playlistId, 'new');
      expect(pasted.theme, 'Sprint');
      expect(pasted.cues.single.id, isNot(other.cues.single.id));
      expect(
        sets.last.applyTo(selected).cues.single.id,
        isNot(pasted.cues.single.id),
      );
      expect(pasted.cues.single.copyWith(id: cue.id), cue);
    },
  );
  test('no name, rating, namespace or provider fallback', () {
    final e = version('common');
    final h = history([
      plan('A', [
        e,
        e.duplicate(),
        version('other'),
        version('common', rating: 'Explicit'),
        track('common'),
        Entry(e.song.copyWith(source: 'missing')),
        Entry(e.song.copyWith(appleMusicId: null)),
        Entry(e.song.copyWith(source: 'preview')),
      ]),
    ]);
    expect(h.search(''), hasLength(4));
    expect(h.matches(e), hasLength(1));
    expect(h.matches(version('new')), isEmpty);
    expect(h.matches(version('common', rating: null)), isEmpty);
    expect(h.matches(Entry(e.song, const [], '', null, 'Clean')), isEmpty);
    expect(
      h.matches(
        Entry(
          e.song.copyWith(duration: const Duration(seconds: 45)),
          const [],
          '',
          e.recording,
        ),
      ),
      isEmpty,
    );
  });
  test(
    'use only other saved classes, including uncued tracks and silent rehearsal',
    () {
      final a = plan('Alpha', [
        track('song'),
        demoTracks().first.withCues([cue]),
      ]);
      final b = plan('Beta', [
        track('song').duplicate(),
        track('second').withCues([]),
      ]);
      expect(
        history([a, b], editing: 'Alpha').matches(track('song')).single.source,
        'Beta',
      );
      expect(
        history([a, b], editing: 'Beta').search('', demoOnly: true),
        hasLength(1),
      );
      expect(history([a]).matches(demoTracks().first), hasLength(1));
      expect(history([b]).search('second'), hasLength(1));
      expect(history([b]).matches(track('second')), isEmpty);
      expect(history([]).matches(track('song')), isEmpty);
    },
  );
  test('skip invalid legacy cue sets but keep the song available blank', () {
    final e = track('A');
    final h = history([
      plan('X', [
        e.withCues([cue, cue.copyWith(id: 'another')]),
        e.withCues([cue.copyWith(offset: e.song.duration)]),
      ]),
    ]);
    expect(h.matches(e), isEmpty);
    expect(h.search(''), hasLength(1));
  });
}
