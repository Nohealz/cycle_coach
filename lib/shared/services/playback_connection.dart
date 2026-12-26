import '../music/connectors/music_connector.dart';
import 'playback_queue.dart';

/// Owns the native resource from the first load attempt through an acknowledged
/// stop. Even a load timeout can leave a queue running on the platform.
class PlaybackConnection {
  PlaybackConnection(this._music, this._plan);
  final MusicConnector _music;
  final PlaybackQueue _plan;

  static const stopWarning =
      'Could not confirm playback stopped. Check your music and try End class again.';
  bool _loaded = false;
  bool _stopPending = false;
  bool get loaded => _loaded;
  bool get stopPending => _stopPending;

  Future<void> load(int index, {required bool isSession}) async {
    _loaded = true;
    if (_music case final QueueAudio audio
        when audio.supportsQueue && isSession) {
      await _plan.loadRun(audio, index);
    } else {
      await _music.load(_plan.queue[index].entry);
    }
  }

  Future<void> stop() async {
    if (!_loaded) return;
    _stopPending = true;
    await _music.stop();
    _plan.clearRun();
    _loaded = false;
    _stopPending = false;
  }
}
