import 'package:cycle_coach/shared/models/cue_card.dart';

class CueWindow {
  const CueWindow(this.current, this.next, this.remaining);
  final CueCard? current, next;
  final Duration remaining;
  bool warnsWithin(int seconds) =>
      next != null && remaining <= Duration(seconds: seconds);
  factory CueWindow.at(List<CueCard> sorted, Duration position) {
    // Upper bound keeps an exact timestamp active, including 00:00.
    var low = 0, high = sorted.length;
    while (low < high) {
      final mid = low + ((high - low) ~/ 2);
      if (sorted[mid].offset <= position) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    final current = low == 0 ? null : sorted[low - 1];
    final next = low == sorted.length ? null : sorted[low];
    return CueWindow(
      current,
      next,
      next == null ? Duration.zero : next.offset - position,
    );
  }
}
