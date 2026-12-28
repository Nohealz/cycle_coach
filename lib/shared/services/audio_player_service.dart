import 'dart:async';
import 'playback_clock.dart';
import 'playback_connection.dart';
import 'playback_queue.dart';
export 'playback_queue.dart' show QueuedTrack, buildQueue, Boundary;
import 'package:flutter/foundation.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/features/classes/data/cue_repo.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';

// The silent rehearsal clock is independent of the platform playback clock.
final _monotonic = Stopwatch()..start();
Duration _elapsed() => _monotonic.elapsed;
final rehearsalTimeProvider = Provider<Duration Function()>((_) => _elapsed);

/// The only owner of the transport clock. UI navigation never calls select().
class RidePlayer extends ChangeNotifier {
  RidePlayer(
    this.music,
    List<QueuedTrack> tracks, {
    this.keepScreenOn = true,
    this.elapsed = _elapsed,
    this.wallClock = DateTime.now,
    this.silent = false,
    this.isSession = false,
    this.requestFocus,
    Preferences preferences = const Preferences(),
  }) : _plan = PlaybackQueue(music, tracks, preferences);
  final PlaybackQueue _plan;
  late final _connection = PlaybackConnection(music, _plan);
  late final _clock = PlaybackClock(_plan, elapsed, wallClock);
  final MusicConnector music;
  final Future<bool> Function(Duration remaining)? requestFocus;
  bool _askedFocus = false;
  bool _openingFocus = false;
  List<QueuedTrack> get queue => _plan.queue;
  final bool keepScreenOn, silent, isSession;
  final Duration Function() elapsed;
  final DateTime Function() wallClock;
  Preferences get preferences => _plan.preferences;
  Timer? _timer;
  Duration? _confirmStartUntil;
  bool _pausePending = false;
  Duration _startedAt = Duration.zero;
  Duration get _demoPosition => _base + (elapsed() - _startedAt);
  Duration _base = Duration.zero;
  int _epoch = 0;
  bool _busy = false,
      _disposed = false,
      _polling = false,
      _playing = false,
      _started = false,
      _finished = false,
      _interrupted = false,
      _waiting = false,
      _checked = false,
      _locked = false,
      _closing = false;
  Completer<void>? _operation;
  String? _playbackError;
  Map<String, String> _problems = const {};
  Map<String, String> get trackProblems => _problems;
  Map<String, LibraryIssue> _issues = const {};
  LibraryIssue? _playbackIssue;
  LibraryIssue? issueFor(String id) =>
      _playbackIssue != null && reviewId == id ? _playbackIssue : _issues[id];
  String? get reviewId {
    if (playing || silent || (_issues.isEmpty && _playbackIssue == null)) {
      return null;
    }
    final issue = _playbackIssue;
    if (issue != null) return issue.occurrence ?? entry.song.id;
    final first = queue
        .where((q) => _problems.containsKey(q.entry.song.id))
        .firstOrNull;
    final id = first?.entry.song.id;
    return _issues.containsKey(id) ? id : null;
  }

  Future<Map<String, String>>? _check;
  bool get checkingTracks => _check != null;
  String? get error {
    if (_connection.stopPending) return PlaybackConnection.stopWarning;
    if (_playbackError != null || _problems.isEmpty) return _playbackError;
    final bad = queue
        .firstWhere((q) => _problems.containsKey(q.entry.song.id))
        .entry
        .song;
    final count = _problems.length > 1
        ? '${_problems.length} songs need attention. '
        : '';
    return '$count${bad.title} · ${_problems[bad.id]}';
  }

  bool _startingWorkout = false;
  bool get startingWorkout => _startingWorkout;
  bool get showWorkoutStart =>
      kind == PlaylistKind.pre &&
      first(PlaylistKind.workout) >= 0 &&
      !finished &&
      !waiting;
  bool get canStartWorkout => showWorkoutStart && playing && !locked && !busy;
  int get index => _clock.index;
  Entry get entry => queue[index].entry;
  PlaylistKind get kind => queue[index].kind;
  Duration get position => _clock.position;
  Duration get length => entry.song.duration;
  bool get busy => _busy || _closing;
  bool get playing => _playing;
  // A pause, a section break or returning to the player is still the same ride.
  bool get hasStarted => _started;
  bool get finished => _finished;
  bool get waiting => _waiting;
  bool get locked => _locked;
  bool get demo => silent || isDemo(entry);
  bool get disconnected => preferences.get(Pref.disconnected);
  CueWindow get cues => CueWindow.at(entry.cues, position);
  Duration get sectionElapsed => _clock.sectionElapsed;
  Duration get sectionRemaining => _clock.sectionRemaining;
  Duration get remaining => _clock.remaining;
  bool get workoutEnded => _clock.workoutEnded;
  DateTime? get workoutEnd => _clock.workoutEnd;
  int first(PlaylistKind section) => _plan.first(section);
  int? get following => index + 1 < queue.length ? index + 1 : null;
  Boundary get boundary => _plan.boundaryAt(index);
  int? get nextIndex => boundary == Boundary.repeat ? first(kind) : following;
  bool repeats(PlaylistKind section) => _plan.repeats(section);
  bool repeatsAt(int i) => _plan.boundaryAt(i) == Boundary.repeat;

  Future<bool> turnOffRepeat(PlaylistKind section) async {
    if (locked || busy || !repeats(section)) return false;
    var changed = false;
    await _command(() async {
      if (_plan.nativeLoop == section) {
        try {
          // The native player can loop the entire section while Dart sleeps.
          // Change repeat in place without stopping or seeking the music.
          await (music as QueueAudio).disableRepeat();
        } catch (_) {
          _playbackError = 'Could not turn off repeat. Try again.';
          return;
        }
      }
      _plan.stopRepeating(section);
      changed = true;
    });
    return changed;
  }

  void configure(Preferences prefs) {
    if (_disposed) return;
    final before = preferences;
    _plan.preferences = prefs;
    if (before.get(Pref.preflight) != prefs.get(Pref.preflight) ||
        before.get(Pref.disconnected) != disconnected) {
      _checked = false;
      _problems = const {};
      _issues = const {};
      _playbackIssue = null;
      _check = null;
    }
    if (playing && before.get(Pref.awake) != prefs.get(Pref.awake)) {
      unawaited(_awake(true));
    }
    _notify();
  }

  void toggleLock() {
    _locked = !_locked;
    _notify();
  }

  void updateEntry(Entry changed) {
    final i = queue.indexWhere((q) => q.entry.song.id == changed.song.id);
    if (i < 0) return;
    // Editing metadata must never replace the active source or duration.
    queue[i] = (
      entry: Entry(
        queue[i].entry.song,
        changed.cues,
        changed.theme,
        queue[i].entry.recording,
        queue[i].entry.rating,
      ),
      kind: queue[i].kind,
    );
    _notify();
  }

  // Recheck the selected MusicKit ID before the save. Never alter an active
  // queue, skip a song, or start audio as part of a repair.
  Future<bool> chooseCopy(
    String id,
    String copyId,
    Future<void> Function(Entry) save,
  ) async {
    if (busy ||
        locked ||
        hasStarted ||
        checkingTracks ||
        disconnected ||
        _disposed) {
      return false;
    }
    final i = queue.indexWhere((q) => q.entry.song.id == id);
    if (i < 0 || !music.supportsLibraryCopies) return false;
    final problem = issueFor(id);
    final choice = problem?.copies
        .where((copy) => copy.playable && copy.id == copyId)
        .firstOrNull;
    if (problem == null || choice == null) return false;
    final current = queue[i];
    final next = current.entry.withLibrarySongId(copyId, rating: choice.rating);
    var saved = false;
    await _command(() async {
      try {
        if (!await music.available(next)) {
          throw const LibraryIssue('unplayable');
        }
      } on LibraryIssue catch (issue) {
        final failure = issue.afterSelection(problem, copyId, id);
        _playbackIssue = failure;
        _playbackError = failure.message;
        return;
      }
      if (_disposed ||
          _closing ||
          disconnected ||
          locked ||
          queue[i].entry != current.entry) {
        return;
      }
      try {
        await save(next);
      } catch (_) {
        _playbackError = 'Could not save the copy. Please try again.';
        return;
      }
      if (_disposed || _closing) return;
      queue[i] = (kind: current.kind, entry: next);
      _checked = false;
      saved = true;
      await checkClass(requestAccess: false);
    });
    return saved && !trackProblems.containsKey(id);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _awake(bool on) async {
    if (!keepScreenOn) return;
    try {
      await music.keepAwake(on && preferences.get(Pref.awake));
    } catch (_) {
      /* Wake lock is best effort. */
    }
  }

  void _cancel() {
    _epoch++;
    _timer?.cancel();
    _confirmStartUntil = null;
    _pausePending = false;
    _clock.pause();
    if (_playing) unawaited(_awake(false));
    _playing = false;
  }

  Future<void> _stop() async {
    _cancel();
    await _connection.stop();
  }

  Future<void> _command(Future<void> Function() action) async {
    if (busy || _disposed) return;
    _busy = true;
    _operation = Completer<void>();
    _epoch++;
    _playbackError = null;
    _playbackIssue = null;
    _notify();
    try {
      if (_connection.stopPending) await _stop();
      await action();
      if (_disposed || _closing) {
        await _stop();
      } else if (_interrupted && _playing) {
        await _pause();
      }
    } catch (failure) {
      try {
        await _stop();
      } catch (_) {
        _playbackError = PlaybackConnection.stopWarning;
        return;
      }
      if (failure is LibraryIssue &&
          (failure.summary != null || failure.copies.isNotEmpty)) {
        _playbackIssue = failure;
      }
      _playbackError = failure is LibraryIssue
          ? failure.message
          : 'Playback stopped. Check your library access and connection, then try again.';
    } finally {
      _startingWorkout = false;
      _busy = false;
      _operation!.complete();
      _operation = null;
      _notify();
    }
  }

  bool get _aborted => _disposed || _closing || _interrupted;
  Future<void> _prepare() async {
    if (_aborted || demo) return;
    if (disconnected) throw const LibraryIssue('disconnected');
    if (_connection.loaded) return;
    if (music.trackId(entry) == null || !music.supported) {
      throw const LibraryIssue('missing');
    }
    await music.authorize();
    if (_aborted) return;
    await _connection.load(index, isSession: isSession);
  }

  bool get _shouldCheck =>
      isSession && !silent && preferences.get(Pref.preflight);

  Future<void> checkBeforePlay() async {
    if (_shouldCheck && !_checked && !playing && !busy) {
      await checkClass(requestAccess: false);
    }
  }

  Future<Map<String, String>> checkClass({bool requestAccess = true}) async {
    if (silent || _disposed || _closing) return const {};
    final active = _check;
    if (active != null) return active;
    _playbackError = null;
    _playbackIssue = null;
    final prefs = preferences;
    final issues = <String, LibraryIssue>{};
    final task = checkTracks(
      [for (final q in queue) q.entry],
      music,
      requestAccess: requestAccess,
      onIssue: (id, issue) {
        if (issue.summary != null || issue.copies.isNotEmpty) {
          issues[id] = issue;
        }
      },
      disconnected: disconnected,
      cancelled: () =>
          _disposed ||
          _closing ||
          prefs.get(Pref.disconnected) != disconnected ||
          prefs.get(Pref.preflight) != preferences.get(Pref.preflight),
    );
    _check = task;
    _notify();
    try {
      final result = await task;
      if (!_disposed && !_closing && _check == task) {
        _problems = Map.unmodifiable(result);
        _issues = issues;
        _checked = result.isEmpty;
      }
      return _problems;
    } finally {
      if (_check == task) {
        _check = null;
        _notify();
      }
    }
  }

  Future<void> _start() async {
    if (length <= Duration.zero) throw const LibraryIssue('missing');
    // A quick Play tap joins the initial check. Only an explicit action can
    // request access or retry songs that couldn't be verified.
    if (_check != null) await _check;
    if (_aborted) return;
    if (_shouldCheck && !_checked) {
      await checkClass();
      if (_aborted || !_checked) return;
    }
    if (isSession &&
        !silent &&
        !disconnected &&
        !_askedFocus &&
        requestFocus != null &&
        preferences.get(Pref.classFocus) &&
        queue.any((q) => !isDemo(q.entry))) {
      _askedFocus = true;
      _openingFocus = true;
      try {
        if (!await requestFocus!(remaining)) throw const LibraryIssue('focus');
      } finally {
        _openingFocus = false;
      }
    }
    if (_aborted) return;
    await _prepare();
    if (_aborted) return;
    if (_finished || position >= length) {
      _clock.restart(finished: _finished);
      _finished = false;
      if (!demo) await music.seek(Duration.zero);
    }
    _waiting = false;
    if (demo) {
      _base = position;
      _startedAt = elapsed();
    } else {
      if (position > Duration.zero) await music.seek(position);
      if (_aborted) return;
      await music.play();
      if (_plan.hasRun) {
        _confirmStartUntil = elapsed() + const Duration(milliseconds: 1250);
      }
    }
    _beginClock();
  }

  void _beginClock() {
    _started = true;
    _playing = true;
    _clock.start();
    if (_aborted) return;
    unawaited(_awake(true));
    _timer?.cancel();
    _timer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => unawaited(sample()),
    );
  }

  Future<void> _pause() async {
    if (demo) _clock.position = _clamp(_demoPosition);
    if (_connection.loaded) {
      await music.pause();
      final status = await music.position();
      if (!_disposed) {
        _clock.adopt(status, playing: _playing);
        _clock.position = _clamp(status.position);
      }
    }
    _cancel();
  }

  Future<void> toggle() async {
    if (locked) return;
    if (_waiting && following != null) {
      await select(following!, continuePlaying: true);
      return;
    }
    await _command(() async {
      _interrupted = false;
      if (_playing) {
        await _pause();
        return;
      }
      await _start();
    });
  }

  void interrupt() {
    _interrupted = true;
    if (!busy && _playing) unawaited(_command(_pause));
  }

  Duration _clamp(Duration time) => time < Duration.zero
      ? Duration.zero
      : time > length
      ? length
      : time;
  Future<void> seek(Duration time) async {
    if (locked) return;
    await _command(() async {
      final value = _clamp(time);
      if (_connection.loaded) await music.seek(value);
      _clock.seek(value);
      _base = value;
      _startedAt = elapsed();
      _finished = _waiting = false;
    });
  }

  Future<void> _move(int target, bool play) async {
    await _stop();
    if (_disposed || _closing) return;
    _clock.changeTrack(target);
    _clock.position = _base = Duration.zero;
    _finished = _waiting = false;
    _notify();
    if (play && !_interrupted) await _start();
  }

  Future<void> select(int target, {bool continuePlaying = false}) async {
    if (locked || target < 0 || target >= queue.length) return;
    await _command(() async {
      _interrupted = false;
      await _move(target, continuePlaying);
    });
  }

  Future<void> startWorkout() async {
    if (!canStartWorkout) return;
    final target = first(PlaylistKind.workout);
    await _command(() async {
      _interrupted = false;
      _startingWorkout = true;
      _notify();
      await _move(target, true);
    });
  }

  bool _hidden = false;

  void enterBackground() {
    _hidden = true;
    // Ignore a pending platform read if iOS suspends Dart mid-request.
    if (_plan.hasRun && _polling) _epoch++;
    if (!_openingFocus && !preferences.get(Pref.background)) interrupt();
  }

  // A native Play acknowledgement and the first clock readings can disagree.
  // Keep the last reliable cue until a second reading confirms a pause. Give
  // a new queue a little longer to report its first playing position.
  bool _waitForPause(PositionSample status, {required bool resume}) {
    if (!_plan.hasRun || !_playing) return false;
    if (status.playing ||
        status.ended ||
        resume ||
        status.occurrence != entry.song.id) {
      _confirmStartUntil = null;
      _pausePending = false;
      return false;
    }
    final first = !_pausePending;
    _pausePending = true;
    final deadline = _confirmStartUntil;
    return first || (deadline != null && elapsed() < deadline);
  }

  // A slow start may finish even after we have shown the pause message.
  // Listen briefly for an already playing queue. Never start or seek audio.
  void _watchPausedQueue() {
    final epoch = _epoch;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (epoch != _epoch || _hidden || _disposed) {
        timer.cancel();
        return;
      }
      if (timer.tick >= 5) timer.cancel();
      unawaited(_sample(probe: true));
    });
  }

  Future<void> sample({bool resume = false}) {
    if (resume) _hidden = false;
    return _sample(resume: resume);
  }

  Future<void> _sample({bool resume = false, bool probe = false}) async {
    if (_connection.stopPending || (_hidden && _plan.hasRun)) return;
    final rejoin = (resume || probe) && _connection.loaded && _plan.hasRun;
    if (busy || _polling || (!_playing && !rejoin) || _disposed) {
      return;
    }
    _polling = true;
    final epoch = _epoch;
    try {
      final PositionSample status;
      if (demo) {
        final now = _demoPosition;
        status = (
          position: now,
          playing: true,
          ended: now >= length,
          occurrence: null,
        );
      } else {
        status = await music.position();
      }
      if (_disposed || epoch != _epoch) return;
      if (probe && (!status.playing || status.ended)) return;
      if (_waitForPause(status, resume: resume)) return;
      final previous = position;
      final oldIndex = index;
      _clock.adopt(status, playing: _playing);
      // Retain the last running timestamp for a late start. The next
      // confirmed position tells us how much of that gap was actually played.
      if (!_pausePending) _clock.tick();
      _clock.position = _clamp(status.position);
      if (rejoin && !_playing && status.playing && !status.ended) {
        _interrupted = false;
        _playbackError = null;
        _playbackIssue = null;
        _beginClock();
        _notify();
      }
      if (status.ended) {
        final action = boundary;
        final next = nextIndex;
        if (kind == PlaylistKind.workout &&
            (next == null || queue[next].kind != PlaylistKind.workout)) {
          // Freeze at the actual end even if the instructor waits before
          // pressing Continue or the workout is the last section.
          _clock.finishWorkout();
        }
        await _command(() async {
          if ((action == Boundary.advance || action == Boundary.repeat) &&
              next != null) {
            await _move(next, true);
          } else {
            await _stop();
            _clock.position = length;
            _waiting = action == Boundary.hold;
            _finished = !_waiting;
          }
        });
        return;
      } else if (!status.playing && _playing) {
        _cancel();
        _playbackError = 'Playback paused. Tap Play to resume.';
        if (_plan.hasRun && !resume) _watchPausedQueue();
      }
      if (!status.playing || previous != position || oldIndex != index) {
        _notify();
      }
    } catch (failure) {
      // A failed optional recheck is not a request to stop the queue.
      // A mismatched occurrence still requires the normal safety stop.
      if (probe && !(failure is LibraryIssue && failure.code == 'changed')) {
        return;
      }
      if (!_disposed && epoch == _epoch) {
        await _command(_stop);
        if (_connection.stopPending) return;
        _playbackError = failure is LibraryIssue
            ? failure.message
            : 'Lost the playback clock. Check the connection and try again.';
        _notify();
      }
    } finally {
      _polling = false;
    }
  }

  /// Release the shared native player before another session may acquire it.
  Future<bool> close() async {
    if (_disposed || _closing) return false;
    _closing = true;
    _cancel();
    await _operation?.future;
    try {
      await _stop();
      return true;
    } catch (_) {
      _closing = false;
      _playbackError = PlaybackConnection.stopWarning;
      _notify();
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancel();
    if (!_busy) unawaited(_stop().catchError((Object _) {}));
    super.dispose();
  }
}
