import 'package:cycle_coach/features/classes/domain/cue_editing.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'package:flutter_test/flutter_test.dart';

List<CueCard> marks(List<int> seconds) => [
  for (final (i, s) in seconds.indexed)
    CueCard(
      id: 'id$i',
      title: 'Cue $i',
      offset: Duration(seconds: s),
      description: 'Note $i',
      duration: const Duration(seconds: 1),
    ),
];

List<int> times(List<CueCard> cues) => [
  for (final c in cues) c.offset.inSeconds,
];

void main() {
  const length = Duration(seconds: 60);
  test('Place on the nearest side of the last cue crossed', () {
    final initial = marks([5, 15, 30, 44]);
    expect(times(moveCue(initial, 3, 1, length)!.cues), [5, 14, 15, 30]);
    expect(times(moveCue(initial, 0, 2, length)!.cues), [15, 30, 31, 44]);
    expect(times(moveCue(initial, 1, 3, length)!.cues), [5, 30, 44, 45]);
    expect(times(moveCue(initial, 1, 0, length)!.cues), [4, 5, 30, 44]);
    expect(moveCue(initial, 1, 1, length)!.cues, same(initial));
  });
  test(
    'Push at zero and at the last second, stopping at the first free slot',
    () {
      final early = marks([0, 1, 2, 8, 10]);
      final late = marks([2, 11, 57, 58, 59]);
      expect(moveCue(early, 4, 0, length)!.shifted, 3);
      expect(moveCue(late, 0, 4, length)!.shifted, 3);
      expect(times(moveCue(early, 4, 0, length)!.cues), [0, 1, 2, 3, 8]);
      expect(times(moveCue(late, 0, 4, length)!.cues), [11, 56, 57, 58, 59]);
      expect(times(moveCue(early, 4, 1, length)!.cues), [0, 1, 2, 3, 8]);
      expect(times(moveCue(late, 0, 3, length)!.cues), [11, 56, 57, 58, 59]);
    },
  );
  test(
    'Use the last legal second for partial songs and guard malformed timings',
    () {
      expect(lastCueSecond(Duration.zero), -1);
      expect(lastCueSecond(const Duration(microseconds: 1)), 0);
      expect(lastCueSecond(const Duration(milliseconds: 60001)), 60);
      expect(
        times(
          moveCue(
            marks([0, 59]),
            0,
            1,
            const Duration(milliseconds: 60001),
          )!.cues,
        ),
        [59, 60],
      );
      for (final seconds in [
        [0, 0],
        [0, 1, 1],
        [0, 60],
        [-1, 10],
        [8, 5],
      ]) {
        final invalid = marks(seconds);
        expect(moveCue(invalid, 0, 1, length), isNull);
        expect(times(invalid), seconds);
      }
      expect(moveCue([], 0, 0, length), isNull);
      expect(moveCue(marks([1]), 0, 1, length), isNull);
      expect(moveCue(marks([1, 5]), -1, 0, length), isNull);
      expect(moveCue(marks([0, 1]), 0, 1, const Duration(seconds: 1)), isNull);
    },
  );
  test('Exhaust every ordering move for every subset of up to nine seconds', () {
    for (var n = 1; n <= 9; n++) {
      for (var mask = 1; mask < 1 << n; mask++) {
        final original = marks([
          for (int i = 0; i < n; i++)
            if ((mask & (1 << i)) != 0) i,
        ]);
        for (var from = 0; from < original.length; from++) {
          for (var to = 0; to < original.length; to++) {
            final input = List<CueCard>.unmodifiable(original);
            final expected = List.of(original);
            final item = expected.removeAt(from);
            expected.insert(to, item);
            final result = moveCue(input, from, to, Duration(seconds: n))!.cues;
            expect(result.length, original.length);
            var prev = -1;
            for (final (i, c) in result.indexed) {
              final s = c.offset.inSeconds;
              if (s <= prev ||
                  s >= n ||
                  c != expected[i].copyWith(offset: c.offset) ||
                  ((i < from && i < to || i > from && i > to) &&
                      c != original[i])) {
                fail(
                  'At $n seconds, ${times(original)} $from -> $to produced ${times(result)}',
                );
              }
              prev = s;
            }
            if (from != to) {
              final separation =
                  (result[to].offset - result[to + (from < to ? -1 : 1)].offset)
                      .abs();
              expect(separation, const Duration(seconds: 1));
            }
          }
        }
      }
    }
  });
}
