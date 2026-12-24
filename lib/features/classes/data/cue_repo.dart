import 'package:cycle_coach/shared/models/cue_card.dart';

class CueWindow {
  const CueWindow(this.current, this.next, this.remaining);
  final CueCard? current, next;
  final Duration remaining;
  bool get warning => next != null && remaining <= const Duration(seconds: 10);
  factory CueWindow.at(List<CueCard> sorted, Duration position) {
    CueCard? current;
    for (final cue in sorted) {
      if (cue.offset > position) {
        return CueWindow(current, cue, cue.offset - position);
      }
      current = cue;
    }
    return CueWindow(current, null, Duration.zero);
  }
}
