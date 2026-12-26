import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';

final classFilesProvider = Provider((_) => ClassFiles());

class ClassFiles {
  static const channel = MethodChannel('cycle_coach/files');
  bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  void listen(VoidCallback? available) {
    channel.setMethodCallHandler(
      available == null
          ? null
          : (call) async {
              if (call.method == 'filesAvailable') available();
            },
    );
  }

  Future<String?> takePending() => channel.invokeMethod<String>('takePending');
  Future<String?> pick() => channel.invokeMethod<String>('pick');
  Future<bool> export(String name, String data, {required bool share}) async =>
      await channel.invokeMethod<bool>(share ? 'share' : 'save', {
        'name': name,
        'data': data,
      }) ??
      false;
}

const maxFileSize = 8 * 1024 * 1024;

Ride _mapEntries(Ride ride, Entry Function(Entry) convert) => Ride(
  id: ride.id,
  name: ride.name,
  createdAt: ride.createdAt,
  updatedAt: ride.updatedAt,
  shufflePre: ride.shufflePre,
  shufflePost: ride.shufflePost,
  sections: ride.sections.map((k, v) => MapEntry(k, v.map(convert).toList())),
);

// Device IDs can identify a different song on another phone. Never load media,
// follow links or accept a playback ID supplied by an external document.
Ride _portable(Ride ride) => _mapEntries(
  ride,
  (e) => Entry(
    e.song.copyWith(
      previewUrl: null,
      artworkUrl: null,
      appleMusicId: null,
      spotifyId: null,
      source: isDemo(e) ? 'demo' : 'missing',
    ),
    e.cues,
    e.theme,
    null,
    e.rating,
  ),
);

String exportPlans(List<Ride> rides) {
  final raw = encodeLibrary(rides.map(_portable).toList());
  if (utf8.encode(raw).length > maxFileSize) {
    throw const FormatException(
      'Library too large. Share classes individually.',
    );
  }
  return raw;
}

List<Ride> readPlans(String raw) {
  if (raw.length > maxFileSize || utf8.encode(raw).length > maxFileSize) {
    throw const FormatException('File exceeds 8 MB.');
  }
  try {
    final rides = decodeLibrary(raw.trim());
    for (final e in rides.expand((r) => r.entries)) {
      if (e.cues.map((c) => c.offset).toSet().length != e.cues.length) {
        throw const FormatException();
      }
      if (e.song.duration > const Duration(days: 1) ||
          e.cues.any(
            (c) =>
                c.id.isEmpty ||
                c.offset > const Duration(days: 1) ||
                (c.duration?.isNegative ?? false),
          )) {
        throw const FormatException();
      }
    }
    return rides.map(_portable).toList();
  } catch (_) {
    throw const FormatException('This is not a valid Cycle Coach file.');
  }
}

String _normalized(String? value) =>
    (value ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Match only in the selected library and only on the user's request.
/// Never guess between multiple recordings or a partially searched result.
Future<List<Ride>> matchPlans(
  List<Ride> rides,
  MusicConnector music, {
  bool Function()? cancelled,
  void Function(int current, int total)? progress,
}) async {
  if (!music.supported) throw const LibraryIssue('bridge');
  await music.authorize();
  final groups = <String, List<Entry>>{};
  for (final e in rides.expand((r) => r.entries)) {
    final s = e.song;
    if (isDemo(e) || s.artist.trim().isEmpty || s.duration <= Duration.zero) {
      continue;
    }
    (groups[_normalized(s.title)] ??= []).add(e);
  }
  final checks = RecordingChecks(music);
  final results = <String, Entry>{};
  var current = 0;
  for (final title in groups.keys) {
    if (cancelled?.call() == true) break;
    progress?.call(++current, groups.length);
    final candidates = <Entry>[];
    int? offset = 0;
    for (var page = 0; page < 5 && offset != null; page++) {
      if (cancelled?.call() == true) break;
      final result = await music.browse(query: title, offset: offset);
      candidates.addAll(
        result.tracks.where(
          (e) =>
              e.song.source == music.source &&
              _normalized(e.song.title) == title,
        ),
      );
      offset = result.nextOffset;
    }
    if (offset != null) continue;
    for (final e in groups[title]!) {
      if (cancelled?.call() == true) break;
      final s = e.song;
      final artist = _normalized(s.artist);
      final album = _normalized(s.album);
      final matches = candidates
          .where((candidate) {
            final other = candidate.song;
            // A missing or conflicting rating needs a deliberate replacement.
            return (e.rating == null || e.rating == candidate.rating) &&
                artist == _normalized(other.artist) &&
                (album.isEmpty || album == _normalized(other.album)) &&
                (s.duration - other.duration).abs() <=
                    const Duration(seconds: 1) &&
                e.cues.every((cue) => cue.offset < other.duration);
          })
          .take(2)
          .toList();
      if (matches.length != 1) continue;
      final candidate = matches.single;
      if (trackProblem(candidate, music) != null) continue;
      try {
        if (!await checks.available(candidate)) continue;
      } on LibraryIssue catch (issue) {
        // Leave this song unlinked, but still import the other matches.
        if (issue.isTrackIssue) continue;
        rethrow;
      }
      results[s.id] = e.replacingSong(candidate);
    }
  }
  return rides
      .map((r) => _mapEntries(r, (e) => results[e.song.id] ?? e))
      .toList();
}
