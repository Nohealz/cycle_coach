import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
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

/// Only one transition can own the player at a time. An in-flight sample from
/// the previous song is invalid as soon as a transport command begins.
class RidePlayer extends ChangeNotifier {
  RidePlayer(
    this.music,
    this.queue, {
    this.keepScreenOn = true,
    this.elapsed = _elapsed,
  }) : assert(queue.isNotEmpty);
  final MusicConnector music;
  final List<QueuedTrack> queue;
  final bool keepScreenOn;
  final Duration Function() elapsed;
  Duration _startedAt = Duration.zero;
  Duration get _demoPosition => _base + (elapsed() - _startedAt);
  Timer? _timer;
  Duration _base = Duration.zero;
  Duration _position = Duration.zero;
  int _index = 0, _epoch = 0;
  bool _busy = false,
      _disposed = false,
      _polling = false,
      _loaded = false,
      _playing = false,
      _finished = false,
      _interrupted = false;
  String? error;
  int get index => _index;
  Entry get entry => queue[index].entry;
  PlaylistKind get kind => queue[index].kind;
  Duration get position => _position;
  Duration get length => entry.song.duration;
  bool get busy => _busy;
  bool get playing => _playing;
  bool get finished => _finished;
  bool get demo => isDemo(entry);
  CueWindow get cues => CueWindow.at(entry.cues, position);
  Duration get remaining =>
      length -
      position +
      Ride.totalTime(queue.skip(index + 1).map((q) => q.entry));
  void updateEntry(Entry changed) {
    if (changed.song.id != entry.song.id) return;
    queue[_index] = (entry: changed, kind: kind);
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _awake(bool on) async {
    if (!keepScreenOn) return;
    try {
      await music.keepAwake(on);
    } catch (_) {
      /* Wake lock is best effort. */
    }
  }

  void _cancel() {
    _epoch++;
    _timer?.cancel();
    _playing = false;
    unawaited(_awake(false));
  }

  Future<void> _stop() async {
    _cancel();
    if (_loaded) {
      await music.stop();
      _loaded = false;
    }
  }

  Future<void> _command(Future<void> Function() action) async {
    if (_busy || _disposed) return;
    _busy = true;
    _epoch++;
    error = null;
    _notify();
    try {
      await action();
      if (_disposed || _interrupted) {
        if (_disposed) {
          await _stop();
        } else if (_playing) {
          await _pause();
        }
      }
    } catch (failure) {
      _cancel();
      if (_loaded) {
        try {
          await music.stop();
        } catch (_) {}
      }
      _loaded = false;
      error = failure is LibraryIssue
          ? failure.message
          : 'Playback stopped. Check your library access and connection, then try again.';
    } finally {
      _busy = false;
      _notify();
    }
  }

  Future<void> _prepare() async {
    if (_disposed || _loaded || demo) return;
    if (entry.song.source != music.source || !music.supported) {
      throw StateError('Relink track');
    }
    await music.authorize();
    if (_disposed) return;
    _loaded = true;
    await music.load(entry);
  }

  Future<void> _start() async {
    if (length <= Duration.zero) throw StateError('Unknown track length');
    await _prepare();
    if (_disposed || _interrupted) return;
    if (_finished || _position >= length) {
      _position = Duration.zero;
      _finished = false;
      if (!demo) await music.seek(Duration.zero);
    }
    if (demo) {
      _base = _position;
      _startedAt = elapsed();
    } else {
      if (_position > Duration.zero) await music.seek(_position);
      if (_disposed || _interrupted) return;
      await music.play();
    }
    if (_disposed) {
      await _stop();
      return;
    }
    _playing = true;
    unawaited(_awake(true));
    _timer?.cancel();
    _timer = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => unawaited(sample()),
    );
  }

  Future<void> _pause() async {
    if (demo) {
      _position = _clamp(_demoPosition);
    }
    _cancel();
    if (_loaded) {
      await music.pause();
      // Pausing between polls can otherwise rewind several seconds at 12×.
      if (!_disposed) _position = _clamp((await music.position()).position);
    }
  }

  Future<void> toggle() => _command(() async {
    _interrupted = false;
    if (_playing) {
      await _pause();
      return;
    }
    await _start();
  });
  void interrupt() {
    _interrupted = true;
    if (!_busy && _playing) unawaited(_command(_pause));
  }

  Duration _clamp(Duration time) => time < Duration.zero
      ? Duration.zero
      : time > length
      ? length
      : time;
  Future<void> seek(Duration time) => _command(() async {
    final value = _clamp(time);
    if (_loaded) await music.seek(value);
    _base = _position = value;
    _startedAt = elapsed();
    _finished = false;
  });
  Future<void> select(int target, {bool continuePlaying = false}) async {
    if (target < 0 || target >= queue.length) return;
    await _command(() async {
      await _stop();
      if (_disposed) return;
      _index = target;
      _position = _base = Duration.zero;
      _finished = false;
      _notify();
      if (continuePlaying && !_interrupted) await _start();
    });
  }

  Future<void> sample() async {
    if (_busy || _polling || !_playing || _disposed) return;
    _polling = true;
    final epoch = _epoch;
    try {
      final PositionSample status;
      if (demo) {
        final now = _demoPosition;
        status = (position: now, playing: true, ended: now >= length);
      } else {
        status = await music.position();
      }
      if (_disposed || epoch != _epoch) return;
      _position = _clamp(status.position);
      if (status.ended) {
        if (index + 1 < queue.length) {
          await select(index + 1, continuePlaying: true);
        } else {
          await _command(() async {
            await _stop();
            _position = length;
            _finished = true;
          });
        }
      } else if (!status.playing) {
        _cancel();
        error = 'Playback paused. Tap Play to resume.';
      }
      _notify();
    } catch (failure) {
      if (!_disposed && epoch == _epoch) {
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

  @override
  void dispose() {
    _disposed = true;
    _cancel();
    if (!_busy) unawaited(_stop().catchError((Object _) {}));
    super.dispose();
  }
}
