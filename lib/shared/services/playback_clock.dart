import 'package:cycle_coach/features/classes/domain/ride.dart';
import '../music/connectors/music_connector.dart';
import 'playback_queue.dart';

/// Wall time estimates the finish. Only monotonic time contributes to elapsed
/// play, so pausing, seeking and clock changes never add idle minutes.
class PlaybackClock {
  PlaybackClock(this.plan, this.elapsed, this.wallClock);
  final PlaybackQueue plan;
  final Duration Function() elapsed;
  final DateTime Function() wallClock;
  List<QueuedTrack> get queue => plan.queue;
  int _index = 0;
  int get index => _index;
  PlaylistKind get kind => queue[index].kind;
  Duration position = Duration.zero;
  Duration _played = Duration.zero;
  Duration? _sectionStarted;
  DateTime? _workoutEndedAt;

  void start() => _sectionStarted = _lastTick = elapsed();
  void tick() => _lastTick = elapsed();
  void pause() {
    _played = sectionElapsed;
    _sectionStarted = null;
  }

  void finishWorkout() => _workoutEndedAt ??= wallClock();

  void restart({required bool finished}) {
    if (finished) _played = Duration.zero;
    if (kind == PlaylistKind.workout) _workoutEndedAt = null;
    position = Duration.zero;
  }

  void seek(Duration value) {
    if (workoutEnded &&
        kind == PlaylistKind.workout &&
        value < queue[index].entry.song.duration) {
      _workoutEndedAt = null;
      _played = Duration.zero;
    }
    position = value;
    tick();
  }

  // Played time ignores seeks and pauses. Time left follows the actual
  // queue position, including skips and the current pass through a loop.
  Duration get sectionElapsed =>
      _played +
      (_sectionStarted == null ? Duration.zero : elapsed() - _sectionStarted!);
  Duration get sectionRemaining => plan.left(index, position);

  // Class Focus needs all planned music, including the cooldown.
  Duration get remaining {
    var total = sectionRemaining;
    for (final section in PlaylistKind.values) {
      if (section.index > kind.index) {
        total += plan.total(section) ?? Duration.zero;
      }
    }
    return total;
  }

  bool get workoutEnded => _workoutEndedAt != null;
  DateTime? get workoutEnd {
    if (workoutEnded || kind == PlaylistKind.post) return _workoutEndedAt;
    final workout = plan.total(PlaylistKind.workout);
    if (workout == null) return null;
    return wallClock().add(
      kind == PlaylistKind.pre ? workout : sectionRemaining,
    );
  }

  void changeTrack(int next, {Duration? nativeProgress}) {
    final target = queue[next].kind;
    if (kind != target || (target == PlaylistKind.workout && workoutEnded)) {
      _played = Duration.zero;
      _sectionStarted = null;
      if (target != PlaylistKind.post) {
        _workoutEndedAt = null;
      } else if (kind == PlaylistKind.workout ||
          (nativeProgress != null && plan.first(PlaylistKind.workout) >= 0)) {
        // MusicKit can already be partway into cooldown on app resume.
        _workoutEndedAt ??= wallClock().subtract(
          nativeProgress ?? Duration.zero,
        );
      }
    }
    _index = next;
  }

  /// MusicKit may have crossed multiple tracks while Flutter was suspended.
  /// Rejoin by queue occurrence, including consecutive plays of the same song.
  void adopt(PositionSample status, {required bool playing}) {
    if (!plan.hasRun) return;
    final next = plan.occurrence(status.occurrence);
    if (next == null) throw const LibraryIssue('changed');
    final now = elapsed();
    final last = _lastTick ?? now;
    final gap = now - last;
    // The fast path assumes the section clock was already running. A
    // rejoin, even one poll later, needs the actual playback delta.
    if (playing &&
        next == index &&
        !status.ended &&
        status.playing &&
        gap < const Duration(seconds: 2)) {
      return;
    }

    // Reconstruct just the active section across a background gap. Cap
    // progress at elapsed time so a remote skip cannot add an unplayed song,
    // or a lock-screen pause add idle minutes.
    final target = queue[next].kind;
    var progress = Duration.zero;
    if (playing || status.playing) {
      if (_sectionStarted != null) _played += last - _sectionStarted!;
      for (var i = index; i <= next; i++) {
        if (queue[i].kind != target) continue;
        final end = i == next ? status.position : queue[i].entry.song.duration;
        final start = i == index ? position : Duration.zero;
        if (end > start) progress += end - start;
      }
      if (plan.nativeLoop == target && kind == target) {
        // The queue can wrap back to the same occurrence while Dart sleeps.
        final period = plan.total(kind)!;
        final left = plan.left(next, status.position);
        var delta = sectionRemaining - left;
        const tolerance = Duration(seconds: 1);
        if (delta.isNegative) delta += period;
        if (delta > gap + tolerance) {
          // A backwards skip, not enough elapsed time for a wrap.
          delta = Duration.zero;
        }
        progress = delta;
      }
      if (plan.nativeLoop == target && status.playing) {
        // On resume the first observed cooldown song may already be on
        // another pass. Exclude time spent finishing earlier sections.
        final before = kind == target
            ? Duration.zero
            : sectionRemaining +
                  (kind == PlaylistKind.pre
                      ? plan.total(PlaylistKind.workout) ?? Duration.zero
                      : Duration.zero);
        final extra = gap - before - progress;
        final period = plan.total(target)!;
        if (period > Duration.zero && extra > Duration.zero) {
          final laps = (extra.inMicroseconds / period.inMicroseconds).round();
          if (laps > 0 &&
              (extra - period * laps).abs() <= const Duration(seconds: 1)) {
            progress += period * laps;
          }
        }
      }
      if (progress > gap) progress = gap;
    }
    DateTime? finishedAt;
    if (status.ended &&
        playing &&
        !workoutEnded &&
        kind != PlaylistKind.post &&
        target != PlaylistKind.pre &&
        plan.first(PlaylistKind.workout) >= 0 &&
        (target == PlaylistKind.post ||
            next + 1 == queue.length ||
            queue[next + 1].kind == PlaylistKind.post)) {
      // A native queue can finish at a manual gate minutes before resume.
      // Bound the estimate by the observation time in case of a remote skip.
      final untilEnd =
          sectionRemaining +
          (kind == PlaylistKind.pre
              ? plan.total(PlaylistKind.workout)!
              : Duration.zero);
      if (gap > untilEnd) finishedAt = wallClock().subtract(gap - untilEnd);
    }
    changeTrack(next, nativeProgress: progress);
    if (finishedAt != null) _workoutEndedAt = finishedAt;
    _played += progress;
    _sectionStarted = playing ? now : null;
  }

  Duration? _lastTick;
}
