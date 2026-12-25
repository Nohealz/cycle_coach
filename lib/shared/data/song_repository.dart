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
  MusicConnector music, {
  bool requestAccess = true,
  bool disconnected = false,
  bool Function()? cancelled,
  void Function(String id, LibraryIssue issue)? onIssue,
}) async {
  final problems = <String, String>{};
  bool? authorized;
  var accessProblem = 'Music library access required';
  for (final e in entries) {
    if (cancelled?.call() == true) break;
    final issue = trackProblem(e, music);
    if (issue != null) {
      problems[e.song.id] = issue;
      continue;
    }
    if (isDemo(e)) continue;
    if (authorized == null) {
      try {
        if (disconnected) throw const LibraryIssue('disconnected');
        if (requestAccess) {
          await music.authorize();
        } else {
          // Opening the class must never trigger a permission or sign-in sheet.
          final access = await music.status();
          // The preview uses local fictional songs even before its first
          // simulated connection after a reload.
          final preview =
              music.source == 'preview' && access == LibraryAccess.undetermined;
          if (access != LibraryAccess.authorized && !preview) {
            throw LibraryIssue(access.name);
          }
        }
        authorized = true;
      } catch (error) {
        if (error is LibraryIssue) {
          accessProblem = !requestAccess && error.code == 'undetermined'
              ? 'Tap Play to allow music access and check these songs.'
              : error.message;
        }
        authorized = false;
      }
    }
    if (!authorized) {
      problems[e.song.id] = accessProblem;
      continue;
    }
    try {
      if (cancelled?.call() == true) break;
      if (!await music.available(e)) {
        problems[e.song.id] = music.source == 'apple-ios'
            ? 'Couldn’t verify this song. Tap Check class to retry.'
            : 'No longer in this library';
      }
    } on LibraryIssue catch (error) {
      onIssue?.call(e.song.id, error);
      problems[e.song.id] = error.message;
    } catch (_) {
      problems[e.song.id] = 'Could not check availability';
    }
  }
  return problems;
}
