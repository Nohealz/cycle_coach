import 'ride.dart';
import 'package:cycle_coach/shared/music/connectors/web_upload_connector.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';

Ride sampleRide() {
  final demo = demoTracks();
  Entry withCues(int i, List<(int, String)> cues) => demo[i].withCues([
    for (final (seconds, label) in cues)
      CueCard(
        id: newId(),
        title: label,
        offset: Duration(seconds: seconds),
      ),
  ]);
  return Ride(
    id: newId(),
    sample: true,
    name: 'Rolling hills',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
    sections: {
      PlaylistKind.pre: [
        withCues(0, [
          (0, 'Find your rhythm'),
          (20, 'Relax your shoulders'),
          (75, 'Add a little resistance'),
        ]),
      ],
      PlaylistKind.workout: [
        withCues(1, [
          (0, 'Seated push'),
          (45, 'Lift the pace'),
          (105, 'Recover'),
        ]),
        withCues(2, [
          (0, 'Start the climb'),
          (60, 'Add resistance'),
          (150, 'Back to flat'),
        ]),
      ],
      PlaylistKind.post: [
        withCues(4, [(0, 'Easy spin'), (90, 'Slow the pedals')]),
      ],
    },
  );
}

/// Earlier releases didn't mark samples. Only match the exact original program.
bool isSampleRide(Ride ride) {
  if (ride.entries.any((e) => e.theme.isNotEmpty)) return false;
  if (ride.sample) return true;
  if (ride.name != 'Rolling hills' ||
      ride.entries.any((e) => e.song.source != 'demo')) {
    return false;
  }
  final example = sampleRide();
  for (final section in PlaylistKind.values) {
    final a = ride.sections[section]!, b = example.sections[section]!;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].song.title != b[i].song.title ||
          a[i].song.duration != b[i].song.duration ||
          a[i].cues.length != b[i].cues.length) {
        return false;
      }
      for (var j = 0; j < a[i].cues.length; j++) {
        if (a[i].cues[j].title != b[i].cues[j].title ||
            a[i].cues[j].offset != b[i].cues[j].offset) {
          return false;
        }
      }
    }
  }
  return true;
}
