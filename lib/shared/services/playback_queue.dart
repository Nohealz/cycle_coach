import 'dart:math';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import '../data/song_repository.dart';
import '../music/connectors/music_connector.dart';
import '../settings/preferences.dart';

typedef QueuedTrack = ({PlaylistKind kind, Entry entry});
List<QueuedTrack> buildQueue(Ride ride, {Random? random}) {
  final queue = <QueuedTrack>[];
  for (final kind in PlaylistKind.values) {
    final tracks = [...ride.sections[kind]!];
    if (ride.shuffled(kind)) tracks.shuffle(random);
    for (final track in tracks) {
      queue.add((kind: kind, entry: track));
    }
  }
  return queue;
}

enum Boundary { advance, repeat, hold, complete }

/// Owns section boundaries and the contiguous run delegated to MusicKit.
/// Metadata edits preserve each placement's source, order and duration.
class PlaybackQueue {
  PlaybackQueue(this.music, List<QueuedTrack> tracks, this.preferences)
    : queue = List.of(tracks, growable: false),
      assert(tracks.isNotEmpty) {
    for (final (i, q) in queue.indexed) {
      _first.putIfAbsent(q.kind, () => i);
      _last[q.kind] = i;
    }
    for (final q in queue.reversed) {
      final later = _totals[q.kind] ?? Duration.zero;
      _afterInSection.add(later);
      _totals[q.kind] = later + q.entry.song.duration;
    }
  }
  final MusicConnector music;
  Preferences preferences;
  Preferences? _queuePolicy;
  final Map<String, int> _queued = {};
  final List<QueuedTrack> queue;
  final _afterInSection = <Duration>[];
  final _totals = <PlaylistKind, Duration>{};
  final _first = <PlaylistKind, int>{};
  final _last = <PlaylistKind, int>{};

  int first(PlaylistKind section) => _first[section] ?? -1;
  Duration? total(PlaylistKind section) => _totals[section];
  Duration left(int index, Duration position) =>
      queue[index].entry.song.duration -
      position +
      _afterInSection[queue.length - 1 - index];

  bool repeats(PlaylistKind kind) {
    final last = _last[kind];
    return last != null && boundaryAt(last) == Boundary.repeat;
  }

  // A mixed workout/cooldown queue must only repeat its post-workout tail.
  PlaylistKind? _nativeLoop;
  PlaylistKind? get nativeLoop => _nativeLoop;
  bool get hasRun => _queued.isNotEmpty;
  int? occurrence(String? id) => _queued[id];

  void clearRun() {
    _queued.clear();
    _queuePolicy = null;
    _nativeLoop = null;
  }

  void stopRepeating(PlaylistKind kind) {
    final setting = kind == PlaylistKind.pre ? Pref.loopPre : Pref.loopPost;
    _queuePolicy = _queuePolicy?.withValue(setting, false);
    preferences = preferences.withValue(setting, false);
    if (_nativeLoop == kind) _nativeLoop = null;
  }

  Boundary boundaryAt(int i) {
    final prefs = _queuePolicy ?? preferences;
    final end = i == queue.length - 1;
    if (!prefs.get(Pref.advance)) {
      return end ? Boundary.complete : Boundary.hold;
    }
    final kind = queue[i].kind;
    if (i != _last[kind]) return Boundary.advance;
    if (kind == PlaylistKind.pre &&
        prefs.get(Pref.loopPre) &&
        (end || !prefs.get(Pref.startWorkout))) {
      return Boundary.repeat;
    }
    if (kind == PlaylistKind.post && prefs.get(Pref.loopPost)) {
      return Boundary.repeat;
    }
    if (end) return Boundary.complete;
    final auto = prefs.get(
      kind == PlaylistKind.pre ? Pref.startWorkout : Pref.startPost,
    );
    return auto ? Boundary.advance : Boundary.hold;
  }

  bool playable(int i) =>
      !isDemo(queue[i].entry) && music.trackId(queue[i].entry) != null;

  /// A run stops before a manual gate, a silent track or a missing reference.
  int _runEnd(int start) {
    var last = start;
    while (boundaryAt(last) == Boundary.advance && playable(last + 1)) {
      last++;
    }
    return last;
  }

  Future<void> loadRun(QueueAudio audio, int index) async {
    _queuePolicy = preferences;
    final last = _runEnd(index);
    var start = index;
    int? repeatFrom;
    _nativeLoop = null;
    if (boundaryAt(last) == Boundary.repeat) {
      final section = queue[last].kind;
      final loopStart = first(section);
      // Starting partway through a loop still needs the first song on wrap.
      // A silent or missing item splits the run. Dart handles that boundary.
      var complete = true;
      for (var i = loopStart; i < index; i++) {
        if (!playable(i)) {
          complete = false;
          break;
        }
      }
      if (complete) {
        start = min(index, loopStart);
        repeatFrom = loopStart - start;
        _nativeLoop = section;
      }
    }
    final tracks = <Entry>[];
    _queued.clear();
    for (var i = start; i <= last; i++) {
      final entry = queue[i].entry;
      _queued[entry.song.id] = i;
      tracks.add(entry);
    }
    await audio.loadQueue(
      tracks,
      start: index - start,
      repeatFrom: repeatFrom,
      inClass: true,
    );
  }
}
