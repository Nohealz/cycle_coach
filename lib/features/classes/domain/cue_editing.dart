import 'package:cycle_coach/shared/models/cue_card.dart';

/// Cues use whole seconds strictly before the recording ends.
int lastCueSecond(Duration length) => length <= Duration.zero
    ? -1
    : (length - const Duration(microseconds: 1)).inSeconds;

int nextCueNumber(Iterable<CueCard> cues, {int start = 1}) {
  final names = cues.map((cue) => cue.title).toSet();
  var n = start;
  while (names.contains('$n')) {
    n++;
  }
  return n;
}

/// [to] is the final position after removing the moving cue. Only the crossed
/// cues can shift. The original slot always leaves room in a valid sequence.
({List<CueCard> cues, int shifted})? moveCue(
  List<CueCard> cues,
  int from,
  int to,
  Duration length,
) {
  if (from < 0 || from >= cues.length || to < 0 || to >= cues.length) {
    return null;
  }
  if (from == to) return (cues: cues, shifted: 0);

  final last = lastCueSecond(length);
  var previous = -1;
  for (final cue in cues) {
    final second = cue.offset.inSeconds;
    // Never silently rewrite malformed legacy timings.
    if (cue.offset.isNegative || second <= previous || second > last) {
      return null;
    }
    previous = second;
  }

  final moved = List.of(cues);
  final cue = moved.removeAt(from);
  final target = cues[to].offset.inSeconds;
  final earlier = to < from;
  final step = earlier ? 1 : -1;
  // Try one second before/after the crossed cue. If occupied, take its
  // second and push a contiguous run back toward the vacated slot.
  var second = target - step;
  final neighbor = to - step;
  if (second < 0 ||
      second > last ||
      (neighbor >= 0 &&
          neighbor < cues.length &&
          cues[neighbor].offset.inSeconds == second)) {
    second = target;
  }
  moved.insert(to, cue.copyWith(offset: Duration(seconds: second)));
  var shifted = 0;
  for (var i = to + step; i != from + step; i += step) {
    final time = moved[i].offset.inSeconds;
    if (earlier ? time > second : time < second) break;
    shifted++;
    second += step;
    moved[i] = moved[i].copyWith(offset: Duration(seconds: second));
  }
  return (cues: moved, shifted: shifted);
}
