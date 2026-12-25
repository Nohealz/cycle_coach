import 'dart:async';
import 'dart:math';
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
  }) : queue = [...tracks],
       _preferences = preferences,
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
  final Future<bool> Function(Duration remaining)? requestFocus;
  bool _askedFocus = false;
  bool _openingFocus = false;
  bool get openingFocus => _openingFocus;
  Preferences? _queuePolicy;
  final Map<String, int> _queued = {};
  final List<QueuedTrack> queue;
  final _afterInSection = <Duration>[];
  final _totals = <PlaylistKind, Duration>{};
  final _first = <PlaylistKind, int>{};
  final bool keepScreenOn, silent, isSession;
  final Duration Function() elapsed;
  final DateTime Function() wallClock;
  Preferences _preferences;
  Preferences get preferences => _preferences;
  Timer? _timer;
  Duration _startedAt = Duration.zero;
  Duration get _demoPosition => _base + (elapsed() - _startedAt);
  Duration _base = Duration.zero, _position = Duration.zero;
  Duration _played = Duration.zero;
  Duration? _sectionStarted;
  DateTime? _workoutEndedAt;
  int _index = 0, _epoch = 0;
  bool _busy = false,
      _disposed = false,
      _fading = false,
      _polling = false,
      _loaded = false,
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
  int get index => _index;
  Entry get entry => queue[index].entry;
  PlaylistKind get kind => queue[index].kind;
  Duration get position => _position;
  Duration get length => entry.song.duration;
  bool get busy => _busy || _closing;
  bool get playing => _playing;
  // A pause, a section break or returning to the player is still the same ride.
  bool get hasStarted => _started;
  bool get finished => _finished;
  bool get waiting => _waiting;
  bool get locked => _locked;
  bool get demo => silent || isDemo(entry);
  bool get disconnected => _preferences.get(Pref.disconnected);
  bool get canFade =>
      demo || (music is SectionAudio && (music as SectionAudio).canFade);
  CueWindow get cues => CueWindow.at(entry.cues, position);
  // Played time ignores seeks and pauses. Time left follows the actual
  // queue position, including skips and the current pass through a pre loop.
  Duration get sectionElapsed =>
      _played +
      (_sectionStarted == null ? Duration.zero : elapsed() - _sectionStarted!);
  Duration get sectionRemaining =>
      length - position + _afterInSection[queue.length - 1 - index];

  // Class Focus needs all planned music, including the cooldown.
  Duration get remaining {
    var total = sectionRemaining;
    for (final section in PlaylistKind.values) {
      if (section.index > kind.index) {
        total += _totals[section] ?? Duration.zero;
      }
    }
    return total;
  }

  bool get workoutEnded => _workoutEndedAt != null;
  DateTime? get workoutEnd {
    if (workoutEnded || kind == PlaylistKind.post) return _workoutEndedAt;
    final workout = _totals[PlaylistKind.workout];
    if (workout == null) return null;
    return wallClock().add(
      kind == PlaylistKind.pre ? workout : sectionRemaining,
    );
  }

  void _changeTrack(int next, {Duration? nativeProgress}) {
    final target = queue[next].kind;
    if (kind != target || (target == PlaylistKind.workout && workoutEnded)) {
      _played = Duration.zero;
      _sectionStarted = null;
      if (target != PlaylistKind.post) {
        _workoutEndedAt = null;
      } else if (kind == PlaylistKind.workout ||
          (nativeProgress != null && first(PlaylistKind.workout) >= 0)) {
        // MusicKit can already be partway into cooldown on app resume.
        _workoutEndedAt ??= wallClock().subtract(
          nativeProgress ?? Duration.zero,
        );
      }
    }
    _index = next;
  }

  int first(PlaylistKind section) => _first[section] ?? -1;
  int? get following => index + 1 < queue.length ? index + 1 : null;

  /// A section gate takes priority over repeat. The global advance switch
  /// always wins. Empty sections never introduce phantom tracks.
  Boundary get boundary => _boundaryAt(index);
  Boundary _boundaryAt(int i) {
    final prefs = _queuePolicy ?? _preferences;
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

  int? get nextIndex =>
      boundary == Boundary.repeat ? first(PlaylistKind.pre) : following;
  late final int lastPre = queue.lastIndexWhere(
    (q) => q.kind == PlaylistKind.pre,
  );
  bool get repeatsPre =>
      lastPre >= 0 && _boundaryAt(lastPre) == Boundary.repeat;

  Future<bool> turnOffPreRepeat() async {
    if (locked || busy || !repeatsPre) return false;
    var changed = false;
    await _command(() async {
      if (kind == PlaylistKind.pre && _queued.isNotEmpty) {
        try {
          // The native player can loop the entire section while Dart sleeps.
          // Change repeat in place without stopping or seeking the music.
          await (music as QueueAudio).disableRepeat();
        } catch (_) {
          _playbackError = 'Could not turn off repeat. Try again.';
          return;
        }
      }
      _queuePolicy = _queuePolicy?.withValue(Pref.loopPre, false);
      _preferences = _preferences.withValue(Pref.loopPre, false);
      changed = true;
    });
    return changed;
  }

  void configure(Preferences prefs) {
    if (_disposed) return;
    final before = _preferences;
    _preferences = prefs;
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
      await music.keepAwake(on && _preferences.get(Pref.awake));
    } catch (_) {
      /* Wake lock is best effort. */
    }
  }

  void _cancel() {
    _epoch++;
    _timer?.cancel();
    if (_sectionStarted != null) {
      _played = sectionElapsed;
      _sectionStarted = null;
    }
    if (_playing) unawaited(_awake(false));
    _playing = false;
  }

  Future<void> _stop() async {
    _cancel();
    _queued.clear();
    _queuePolicy = null;
    if (_loaded) {
      await music.stop();
      _loaded = false;
    }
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
      await action();
      if (_disposed || _closing) {
        await _stop();
      } else if (_interrupted && _playing) {
        await _pause();
      }
    } catch (failure) {
      _cancel();
      if (_loaded) {
        try {
          await music.stop();
        } catch (_) {}
      }
      _loaded = false;
      _queued.clear();
      _queuePolicy = null;
      if (failure is LibraryIssue &&
          (failure.summary != null || failure.copies.isNotEmpty)) {
        _playbackIssue = failure;
      }
      _playbackError = failure is LibraryIssue
          ? failure.message
          : 'Playback stopped. Check your library access and connection, then try again.';
    } finally {
      _fading = false;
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
    if (_loaded) return;
    if (music.trackId(entry) == null || !music.supported) {
      throw const LibraryIssue('missing');
    }
    await music.authorize();
    if (_aborted) return;
    _loaded = true;
    if (music case final QueueAudio audio
        when audio.supportsQueue && isSession) {
      await _loadRun(audio);
    } else {
      await music.load(entry);
    }
  }

  bool _playable(int i) =>
      !isDemo(queue[i].entry) && music.trackId(queue[i].entry) != null;

  /// A run stops before a manual gate, a silent track or a missing reference.
  int _runEnd(int start) {
    var last = start;
    while (_boundaryAt(last) == Boundary.advance && _playable(last + 1)) {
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
  Future<void> _loadRun(QueueAudio audio) async {
    _queuePolicy = _preferences;
    final last = _runEnd(index);
    var start = index;
    var repeat = false;
    if (_boundaryAt(last) == Boundary.repeat) {
      final pre = first(PlaylistKind.pre);
      repeat = true;
      for (var i = pre; i < index; i++) {
        if (!_playable(i)) {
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

  bool get _shouldCheck =>
      isSession && !silent && _preferences.get(Pref.preflight);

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
    final prefs = _preferences;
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
          prefs.get(Pref.preflight) != _preferences.get(Pref.preflight),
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
        _preferences.get(Pref.classFocus) &&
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
    if (_finished || _position >= length) {
      if (_finished) _played = Duration.zero;
      if (kind == PlaylistKind.workout) _workoutEndedAt = null;
      _position = Duration.zero;
      _finished = false;
      if (!demo) await music.seek(Duration.zero);
    }
    _waiting = false;
    if (demo) {
      _base = _position;
      _startedAt = elapsed();
    } else {
      if (_position > Duration.zero) await music.seek(_position);
      if (_aborted) return;
      await music.play();
    }
    _beginClock();
  }

  void _beginClock() {
    _started = true;
    _playing = true;
    _lastTick = elapsed();
    _sectionStarted = _lastTick;
    if (_aborted) return;
    unawaited(_awake(true));
    _timer?.cancel();
    _timer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => unawaited(sample()),
    );
  }

  Future<void> _pause() async {
    if (demo) _position = _clamp(_demoPosition);
    if (_loaded) {
      await music.pause();
      final status = await music.position();
      if (!_disposed) {
        _adopt(status);
        _position = _clamp(status.position);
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
      if (_loaded) await music.seek(value);
      if (workoutEnded && kind == PlaylistKind.workout && value < length) {
        _workoutEndedAt = null;
        _played = Duration.zero;
      }
      _base = _position = value;
      _lastTick = elapsed();
      _startedAt = elapsed();
      _finished = _waiting = false;
    });
  }

  Future<void> _move(int target, bool play) async {
    await _stop();
    if (_disposed || _closing) return;
    _changeTrack(target);
    _position = _base = Duration.zero;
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
      final fade = Duration(seconds: _preferences.get(Pref.fade));
      final span = fade < length - position ? fade : length - position;
      if (span > Duration.zero && _queued.isNotEmpty && _playable(target)) {
        _queuePolicy = _preferences;
        final run = _run(target, _runEnd(target));
        if (await (music as QueueAudio).transitionToWorkout(run, span)) {
          // MusicKit has already started the workout. Don't reload or play
          // again, which would cut the transition and restart the first song.
          _rememberRun(target, run);
          _changeTrack(target);
          _position = _base = Duration.zero;
          _sectionStarted = _lastTick = elapsed();
          return;
        }
      } else if (span > Duration.zero && canFade) {
        _fading = true;
        if (demo) {
          await Future<void>.delayed(span);
        } else {
          await (music as SectionAudio).fadeOut(span);
        }
      }
      _fading = false;
      if (!_aborted) await _move(target, true);
    });
  }

  /// MusicKit may have crossed multiple tracks while Flutter was suspended.
  /// Rejoin by queue occurrence, including consecutive plays of the same song.
  void _adopt(PositionSample status) {
    if (_queued.isEmpty) return;
    final next = _queued[status.occurrence];
    if (next == null) throw const LibraryIssue('changed');
    final now = elapsed();
    final last = _lastTick ?? now;
    final gap = now - last;
    if (next == index &&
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
    if (_playing || status.playing) {
      if (_sectionStarted != null) _played += last - _sectionStarted!;
      for (var i = index; i <= next; i++) {
        if (queue[i].kind != target) continue;
        final end = i == next ? status.position : queue[i].entry.song.duration;
        final start = i == index ? position : Duration.zero;
        if (end > start) progress += end - start;
      }
      if (next < index && target == kind && boundary == Boundary.repeat) {
        progress = sectionRemaining + status.position;
      }
      if (progress > gap) progress = gap;
    }
    _changeTrack(next, nativeProgress: progress);
    _played += progress;
    _sectionStarted = _playing ? now : null;
    _waiting = _finished = false;
  }

  Duration? _lastTick;
  bool _hidden = false;

  void enterBackground() {
    _hidden = true;
    // Ignore a pending platform read if iOS suspends Dart mid-request.
    if (_queued.isNotEmpty && _polling) _epoch++;
    if (!_openingFocus && !_preferences.get(Pref.background)) interrupt();
  }

  Future<void> sample({bool resume = false}) async {
    if (resume) _hidden = false;
    if (_hidden && _queued.isNotEmpty) return;
    final rejoin = resume && _loaded && _queued.isNotEmpty;
    if ((busy && !_fading) || _polling || (!_playing && !rejoin) || _disposed) {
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
      final previous = _position;
      final oldIndex = index;
      _adopt(status);
      _lastTick = elapsed();
      _position = _clamp(status.position);
      if (rejoin && !_playing && status.playing && !status.ended) {
        _interrupted = false;
        _playbackError = null;
        _playbackIssue = null;
        _beginClock();
        _notify();
      }
      // A manual start owns the transition. Keep showing the live clock,
      // even if the outgoing track ends before the fade completes.
      if (_fading) {
        if (previous != _position) _notify();
        return;
      }
      if (status.ended) {
        final action = boundary;
        final next = nextIndex;
        if (kind == PlaylistKind.workout &&
            (next == null || queue[next].kind != PlaylistKind.workout)) {
          // Freeze at the actual end even if the instructor waits before
          // pressing Continue or the workout is the last section.
          _workoutEndedAt ??= wallClock();
        }
        await _command(() async {
          if ((action == Boundary.advance || action == Boundary.repeat) &&
              next != null) {
            await _move(next, true);
          } else {
            await _stop();
            _position = length;
            _waiting = action == Boundary.hold;
            _finished = !_waiting;
          }
        });
        return;
      } else if (!status.playing && _playing) {
        _cancel();
        _playbackError = 'Playback paused. Tap Play to resume.';
      }
      if (!status.playing || previous != _position || oldIndex != index) {
        _notify();
      }
    } catch (failure) {
      if (!_disposed && !_fading && epoch == _epoch) {
        await _command(_stop);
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
      _playbackError =
          'Could not confirm playback stopped. Check your music and try End class again.';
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
