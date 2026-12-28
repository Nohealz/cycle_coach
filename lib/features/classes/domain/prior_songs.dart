import 'dart:convert';

import 'package:cycle_coach/shared/models/cue_card.dart';
import 'ride.dart';

/// A placement ID or a playlist ID is not the identity of the recording.
/// MusicKit IDs and MediaPlayer persistent IDs are different namespaces.
typedef RecordingKey = ({
  String source,
  String space,
  String id,
  String? rating,
});

RecordingKey? recordingKey(Entry e) {
  final song = e.song;
  if (song.source == 'demo') {
    // Built-in silent tracks have no library ID.
    return (
      source: 'demo',
      space: 'silent',
      id: jsonEncode([song.title, song.artist, song.duration.inMicroseconds]),
      rating: null,
    );
  }
  final id = e.librarySongId ?? song.appleMusicId;
  if (id == null ||
      id.trim().isEmpty ||
      id == '0' ||
      song.source == 'missing') {
    return null;
  }
  return (
    source: song.source,
    space: e.recording == null ? 'picker' : 'library',
    id: id,
    rating: e.rating,
  );
}

class PriorCueSet {
  PriorCueSet._(Entry e, Ride ride)
    : theme = e.theme,
      cues = e.cues,
      source = ride.name,
      _classes = {ride.id};
  final String theme, source;
  final List<CueCard> cues;
  final Set<String> _classes;
  int get classCount => _classes.length;
  String get label => theme.isEmpty ? source : theme;

  // Keep the newly verified recording and its playlist. Only copy coaching.
  Entry applyTo(Entry target) => target.withTheme(theme).withCues([
    for (final c in cues) c.copyWith(id: newId()),
  ]);
}

class _PriorSong {
  _PriorSong(this._source);
  final Entry _source;
  // Normal library searches only need cue set metadata. Allocate a fresh
  // placement if the user visits the combined list.
  late final entry = Entry(
    _source.song.copyWith(id: newId()),
    const [],
    '',
    _source.recording,
    _source.rating,
  );
  final _sets = <String, PriorCueSet>{};
  final _terms = <String>{};
  Iterable<PriorCueSet> get sets => _sets.values;

  void _add(Entry e, Ride ride) {
    _terms.addAll(
      [
        e.song.title,
        e.song.artist,
        ride.name,
        e.theme,
      ].map((s) => s.toLowerCase()),
    );
    if (e.cues.isEmpty) return;
    int previous = -1;
    for (final c in e.cues) {
      if (c.offset.isNegative ||
          c.offset.inSeconds <= previous ||
          c.offset >= e.song.duration) {
        return;
      }
      previous = c.offset.inSeconds;
    }
    // Exclude placement and cue IDs so reusing an unchanged set does not
    // multiply the choices. Different instructions or timings stay distinct.
    final fingerprint = jsonEncode([
      e.theme,
      for (final c in e.cues)
        [
          c.offset.inMicroseconds,
          c.title,
          c.description,
          c.duration?.inMicroseconds,
        ],
    ]);
    _sets
        .putIfAbsent(fingerprint, () => PriorCueSet._(e, ride))
        ._classes
        .add(ride.id);
  }
}

/// A read-only snapshot for one Add Song visit. No second saved library.
class PriorSongs {
  PriorSongs(Iterable<Ride> rides, {required String source, String? editing}) {
    final newest = rides.where((r) => r.id != editing).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    for (final ride in newest) {
      for (final e in ride.entries) {
        if (e.song.source != 'demo' && e.song.source != source) continue;
        if (e.song.duration <= Duration.zero) continue;
        final key = recordingKey(e);
        if (key == null) continue;
        _songs.putIfAbsent(key, () => _PriorSong(e))._add(e, ride);
      }
    }
  }
  final _songs = <RecordingKey, _PriorSong>{};

  bool get hasLibrarySongs => _songs.keys.any((key) => key.source != 'demo');

  List<Entry> search(String input, {bool demoOnly = false}) {
    final term = input.trim().toLowerCase();
    return [
      for (final s in _songs.values)
        if ((!demoOnly || s._source.song.source == 'demo') &&
            (term.isEmpty || s._terms.any((text) => text.contains(term))))
          s.entry,
    ];
  }

  List<PriorCueSet> matches(Entry e) {
    final song = _songs[recordingKey(e)];
    if (song == null) return const [];
    return [
      for (final set in song.sets)
        if (set.cues.last.offset < e.song.duration) set,
    ];
  }
}
