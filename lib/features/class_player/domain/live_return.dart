import 'package:cycle_coach/shared/services/audio_player_service.dart';

/// Track cue and song thresholds separately. Read every sample, including
/// when already live, so opening a preview inside a warning doesn't bounce.
class LiveReturn {
  static const lead = Duration(seconds: 10);
  int? _song;
  String? _cue;
  int? _cueTrack;

  bool crossed(RidePlayer player) {
    final window = player.cues;
    final next = window.next;
    final approaching = next != null && window.remaining <= lead;
    final ending = player.length - player.position <= lead;
    final enteringCue =
        approaching && (_cueTrack != player.index || _cue != next.id);
    final enteringEnd = ending && _song != player.index;
    _cueTrack = player.index;
    _cue = approaching ? next.id : null;
    _song = ending ? player.index : null;
    return player.playing && (enteringCue || enteringEnd);
  }
}
