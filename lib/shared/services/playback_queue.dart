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

  int first(PlaylistKind section) => _first[section] ?? -1;
  Duration? total(PlaylistKind section) => _totals[section];
  Duration left(int index, Duration position) =>
      queue[index].entry.song.duration -
      position +
      _afterInSection[queue.length - 1 - index];

  late final int lastPre = queue.lastIndexWhere(
    (q) => q.kind == PlaylistKind.pre,
  );
  bool get repeatsPre => lastPre >= 0 && boundaryAt(lastPre) == Boundary.repeat;
  bool get nativeLoop =>
      repeatsPre &&
      _queued.containsKey(queue[first(PlaylistKind.pre)].entry.song.id);
  bool get hasRun => _queued.isNotEmpty;
  int? occurrence(String? id) => _queued[id];

  void clearRun() {
    _queued.clear();
    _queuePolicy = null;
  }

  void stopRepeating() {
    _queuePolicy = _queuePolicy?.withValue(Pref.loopPre, false);
    preferences = preferences.withValue(Pref.loopPre, false);
  }

  // Manual gates take priority, even when the next section would normally loop.
  Boundary boundaryAt(int i) {
    final prefs = _queuePolicy ?? preferences;
    final next = i + 1 < queue.length ? i + 1 : null;
    final kind = queue[i].kind;
    final pre = kind == PlaylistKind.pre;
    final leavesPre = pre && (next == null || queue[next].kind != kind);
    final repeat =
        leavesPre &&
        prefs.get(Pref.loopPre) &&
        (next == null || !prefs.get(Pref.startWorkout));
    if (next == null && !repeat) return Boundary.complete;
    if (!prefs.get(Pref.advance)) {
      return next == null ? Boundary.complete : Boundary.hold;
    }
    if (repeat) return Boundary.repeat;
    if (next == null) return Boundary.complete;
    if (queue[next].kind == kind) return Boundary.advance;
    final auto = prefs.get(pre ? Pref.startWorkout : Pref.startPost);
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

  List<Entry> _run(int start, int last) => [
    for (var i = start; i <= last; i++) queue[i].entry,
  ];

  void _rememberRun(int start, List<Entry> entries) {
    _queued.clear();
    for (final (i, e) in entries.indexed) {
      _queued[e.song.id] = start + i;
    }
  }

  /// Queue the entire pre section when looping, even when starting partway in.
  Future<void> loadRun(QueueAudio audio, int index) async {
    _queuePolicy = preferences;
    final last = _runEnd(index);
    var start = index;
    var repeat = false;
    if (boundaryAt(last) == Boundary.repeat) {
      final pre = first(PlaylistKind.pre);
      repeat = true;
      for (var i = pre; i < index; i++) {
        if (!playable(i)) {
          repeat = false;
          break;
        }
      }
      if (repeat) start = pre;
    }
    final tracks = _run(start, last);
    _rememberRun(start, tracks);
    await audio.loadQueue(
      tracks,
      start: index - start,
      repeat: repeat,
      inClass: true,
    );
  }

  Future<bool> transition(int target, Duration fade) async {
    _queuePolicy = preferences;
    final run = _run(target, _runEnd(target));
    if (!await (music as QueueAudio).transitionToWorkout(run, fade)) {
      return false;
    }
    _rememberRun(target, run);
    return true;
  }
}
