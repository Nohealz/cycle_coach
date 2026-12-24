import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/models/song.dart';

List<Entry> demoTracks() => [
  for (final (title, length) in [
    ('Warm-up', 150),
    ('Cadence push', 210),
    ('Rolling hills', 240),
    ('Final climb', 195),
    ('Cool down', 180),
  ])
    Entry(
      Song(
        id: newId(),
        title: title,
        artist: 'Silent rehearsal',
        duration: Duration(seconds: length),
        source: 'demo',
      ),
    ),
];
