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
    var total = Duration.zero;
    for (final q in queue.reversed) {
      _after.add(total);
      total += q.entry.song.duration;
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
  final _after = <Duration>[];
  final _first = <PlaylistKind, int>{};
  final bool keepScreenOn, silent, isSession;
  final Duration Function() elapsed;
  Preferences _preferences;
  Preferences get preferences => _preferences;
  Timer? _timer;
  Duration _startedAt = Duration.zero;
  Duration get _demoPosition => _base + (elapsed() - _startedAt);
  Duration _base = Duration.zero, _position = Duration.zero;
  Duration _workout = Duration.zero;
  Duration? _workoutStarted;
  int _index = 0, _epoch = 0;
  bool _busy = false,
      _disposed = false,
      _fading = false,
      _polling = false,
      _loaded = false,
      _playing = false,
      _finished = false,
      _interrupted = false,
      _waiting = false,
      _checked = false,
      _locked = false,
      _closing = false;
  Completer<void>? _operation;
  String? error;
  PlaylistKind? transition;
  int get index => _index;
  Entry get entry => queue[index].entry;
  PlaylistKind get kind => queue[index].kind;
  Duration get position => _position;
  Duration get length => entry.song.duration;
  bool get busy => _busy || _closing;
  bool get playing => _playing;
  bool get finished => _finished;
  bool get waiting => _waiting;
  bool get locked => _locked;
  bool get demo => silent || isDemo(entry);
  bool get disconnected => _preferences.get(Pref.disconnected);
  bool get canFade =>
      demo || (music is SectionAudio && (music as SectionAudio).canFade);
  CueWindow get cues => CueWindow.at(entry.cues, position);
  Duration get remaining =>
      length - position + _after[queue.length - 1 - index];
  Duration get workoutElapsed =>
      _workout +
      (_workoutStarted == null ? Duration.zero : elapsed() - _workoutStarted!);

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
  PlaylistKind? get nextSection {
    for (final section in PlaylistKind.values) {
      if (section.index > kind.index && first(section) >= 0) return section;
    }
    return null;
  }

  void configure(Preferences prefs) {
    if (_disposed) return;
    final before = _preferences;
    _preferences = prefs;
    if (before.get(Pref.preflight) != prefs.get(Pref.preflight) ||
        before.get(Pref.disconnected) != disconnected) {
      _checked = false;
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
      entry: Entry(queue[i].entry.song, changed.cues, changed.theme),
      kind: queue[i].kind,
    );
    _notify();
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
    if (_workoutStarted != null) {
      _workout = workoutElapsed;
      _workoutStarted = null;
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
    error = null;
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
      error = failure is LibraryIssue
          ? failure.message
          : 'Playback stopped. Check your library access and connection, then try again.';
    } finally {
      _fading = false;
      transition = null;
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

  /// A run stops before a manual gate, a silent track or a missing reference.
  /// Queue the entire pre section when looping, even when starting partway in.
  Future<void> _loadRun(QueueAudio audio) async {
    _queuePolicy = _preferences;
    bool playable(int i) =>
        !isDemo(queue[i].entry) && music.trackId(queue[i].entry) != null;
    var last = index;
    while (_boundaryAt(last) == Boundary.advance && playable(last + 1)) {
      last++;
    }
    var start = index;
    var repeat = false;
    if (_boundaryAt(last) == Boundary.repeat) {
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
    final tracks = <Entry>[];
    for (var i = start; i <= last; i++) {
      final e = queue[i].entry;
      _queued[e.song.id] = i;
      tracks.add(e);
    }
    await audio.loadQueue(
      tracks,
      start: index - start,
      repeat: repeat,
      inClass: true,
    );
  }

  Future<void> _start() async {
    if (length <= Duration.zero) throw const LibraryIssue('missing');
    if (isSession && !_checked && !silent && _preferences.get(Pref.preflight)) {
      if (disconnected && queue.any((q) => !isDemo(q.entry))) {
        throw const LibraryIssue('disconnected');
      }
      final problems = await checkTracks(queue.map((q) => q.entry), music);
      if (_aborted) return;
      if (problems.isNotEmpty) {
        final bad = queue
            .firstWhere((q) => problems.containsKey(q.entry.song.id))
            .entry;
        error = '${bad.song.title} · ${problems[bad.song.id]}';
        return;
      }
      _checked = true;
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
    _playing = true;
    _lastTick = elapsed();
    if (kind == PlaylistKind.workout) _workoutStarted = _lastTick;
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
      _base = _position = value;
      _lastTick = elapsed();
      _startedAt = elapsed();
      _finished = _waiting = false;
    });
  }

  Future<void> _move(int target, bool play) async {
    await _stop();
    if (_disposed || _closing) return;
    _index = target;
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

  Future<void> startSection(PlaylistKind section) async {
    final target = first(section);
    if (locked || target < 0 || section.index <= kind.index) return;
    await _command(() async {
      _interrupted = false;
      transition = section;
      _notify();
      final fade = Duration(seconds: _preferences.get(Pref.fade));
      final span = fade < length - position ? fade : length - position;
      if (playing && span > Duration.zero && canFade) {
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

    // A pause on the lock screen can occupy most of a long background gap.
    // Count only playback progress through workout tracks, bounded by time
    // elapsed so a remote skip cannot add a whole unplayed track.
    if (_playing) {
      if (_workoutStarted != null) _workout += last - _workoutStarted!;
      var work = Duration.zero;
      for (var i = index; i <= next; i++) {
        if (queue[i].kind != PlaylistKind.workout) continue;
        final end = i == next ? status.position : queue[i].entry.song.duration;
        final start = i == index ? position : Duration.zero;
        if (end > start) work += end - start;
      }
      _workout += work < gap ? work : gap;
    }
    _index = next;
    _workoutStarted = _playing && kind == PlaylistKind.workout ? now : null;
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
        error = null;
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
        error = 'Playback paused. Tap Play to resume.';
      }
      if (!status.playing || previous != _position || oldIndex != index) {
        _notify();
      }
    } catch (failure) {
      if (!_disposed && !_fading && epoch == _epoch) {
        await _command(_stop);
        error = failure is LibraryIssue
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
      error =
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
