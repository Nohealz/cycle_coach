import 'package:cycle_coach/features/classes/domain/ride.dart';
import '../music/connectors/music_connector.dart';

bool isDemo(Entry e) => e.song.source == 'demo';
String? trackProblem(Entry entry, MusicConnector music) {
  final s = entry.song;
  if (s.duration <= Duration.zero) {
    return 'Missing duration. Replace this track.';
  }
  if (entry.cues.any((c) => c.offset >= s.duration)) {
    return 'Cue outside track length';
  }
  if (isDemo(entry)) return null;
  if (music.trackId(entry) == null) {
    return 'Relink this track to your library';
  }
  if (!music.supported) {
    return '${music.displayName} is unavailable on this device';
  }
  return null;
}

Future<Map<String, String>> checkTracks(
  Iterable<Entry> entries,
  MusicConnector music,
) async {
  final problems = <String, String>{};
  bool? authorized;
  var accessProblem = 'Music library access required';
  for (final e in entries) {
    final issue = trackProblem(e, music);
    if (issue != null) {
      problems[e.song.id] = issue;
      continue;
    }
    if (isDemo(e)) continue;
    if (authorized == null) {
      try {
        await music.authorize();
        authorized = true;
      } catch (error) {
        if (error is LibraryIssue) accessProblem = error.message;
        authorized = false;
      }
    }
    if (!authorized) {
      problems[e.song.id] = accessProblem;
      continue;
    }
    try {
      if (!await music.available(e)) {
        problems[e.song.id] = music.source == 'apple-ios'
            ? 'No playable library match. Check Music or replace the song.'
            : 'No longer in this library';
      }
    } on LibraryIssue catch (error) {
      problems[e.song.id] = error.message;
    } catch (_) {
      problems[e.song.id] = 'Could not check availability';
    }
  }
  return problems;
}
