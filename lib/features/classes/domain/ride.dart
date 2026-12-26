import 'dart:convert';
import 'package:uuid/uuid.dart';
import 'package:cycle_coach/shared/models/song.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'models/class_model.dart';
import 'models/song_ref.dart';

enum PlaylistKind { pre, workout, post }

extension PlaylistLabel on PlaylistKind {
  String get label => switch (this) {
    PlaylistKind.pre => 'Pre',
    PlaylistKind.workout => 'Workout',
    PlaylistKind.post => 'Post',
  };
  String get title => this == PlaylistKind.workout ? label : '$label-Workout';
}

String newId() => const Uuid().v4();

/// Device-local playback identity. Playlist membership is an extra way to
/// retrieve this song, never permission to substitute a different recording.
class MusicKitSelection {
  const MusicKitSelection(this.id, {this.playlistId, String? rating})
    : rating = rating == 'Clean' || rating == 'Explicit' ? rating : null;

  final String id;
  final String? playlistId, rating;
}

/// Song.id identifies the placement. appleMusicId is the original picker ID.
class Entry {
  Entry(
    this.song, [
    Iterable<CueCard> cues = const [],
    String theme = '',
    this.recording,
    String? contentRating,
  ]) : rating =
           recording?.rating ??
           (contentRating == 'Clean' || contentRating == 'Explicit'
               ? contentRating
               : null),
       theme = theme.trim(),
       cues = List.unmodifiable(
         [...cues]..sort((a, b) => a.offset.compareTo(b.offset)),
       );
  final Song song;
  final MusicKitSelection? recording;
  // A backup can describe the desired version without carrying a device ID.
  final String? rating;
  String? get librarySongId => recording?.id;

  // A manual choice is independent of any previous playlist.
  Entry withLibrarySongId(String id, {String? rating}) =>
      Entry(song, cues, theme, MusicKitSelection(id, rating: rating));
  Entry replacingSong(Entry replacement) => Entry(
    replacement.song.copyWith(id: song.id),
    cues,
    theme,
    replacement.recording,
    replacement.rating,
  );
  final List<CueCard> cues;

  // The same song can have a different teaching goal each time it is used.
  final String theme;
  String get displayTitle => theme.isEmpty ? song.title : theme;
  String get displaySubtitle =>
      theme.isEmpty ? song.artist : '${song.title} · ${song.artist}';
  Entry._themed(Entry source, String value)
    : song = source.song,
      recording = source.recording,
      rating = source.rating,
      cues = source.cues,
      theme = value.trim();
  Entry withTheme(String value) => Entry._themed(this, value);
  Entry withCues(List<CueCard> value) =>
      Entry(song, value, theme, recording, rating);
  Entry duplicate() => Entry(
    song.copyWith(id: newId()),
    cues.map((c) => c.copyWith(id: newId())),
    theme,
    recording,
    rating,
  );
  Map<String, dynamic> toJson() => {
    'song': song.toJson(),
    if (theme.isNotEmpty) 'theme': theme,
    if (rating != null && recording == null) 'contentRating': rating,
    if (recording case final selected?) ...{
      'librarySongId': selected.id,
      if (selected.playlistId != null) 'libraryPlaylistId': selected.playlistId,
      if (selected.rating != null) 'libraryRating': selected.rating,
    },
    'cues': cues.map((c) => c.toJson()).toList(),
  };
  factory Entry.fromJson(Map<String, dynamic> data) => Entry(
    Song.fromJson(data['song']),
    (data['cues'] as List).map((c) => CueCard.fromJson(c)),
    data['theme'] as String? ?? '',
    data['librarySongId'] == null
        ? null
        : MusicKitSelection(
            data['librarySongId'] as String,
            playlistId: data['libraryPlaylistId'] as String?,
            rating: data['libraryRating'] as String?,
          ),
    data['contentRating'] as String?,
  );
}

class Ride {
  Ride({
    required this.id,
    required this.name,
    required this.updatedAt,
    required this.createdAt,
    required Map<PlaylistKind, List<Entry>> sections,
    this.sample = false,
    this.shufflePre = false,
    this.shufflePost = false,
  }) : sections = Map.unmodifiable({
         for (final kind in PlaylistKind.values)
           kind: List<Entry>.unmodifiable(sections[kind] ?? const []),
       });
  final String id, name;
  final DateTime updatedAt, createdAt;
  final Map<PlaylistKind, List<Entry>> sections;
  final bool shufflePre, shufflePost, sample;
  Iterable<Entry> get entries => sections.values.expand((list) => list);
  bool shuffled(PlaylistKind kind) => kind == PlaylistKind.pre
      ? shufflePre
      : kind == PlaylistKind.post && shufflePost;
  Duration get duration => totalTime(entries);
  static Duration totalTime(Iterable<Entry> list) =>
      list.fold(Duration.zero, (d, e) => d + e.song.duration);
  Ride duplicate(String title) => Ride(
    id: newId(),
    name: title,
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
    shufflePre: shufflePre,
    shufflePost: shufflePost,
    sections: sections.map(
      (k, v) => MapEntry(k, v.map((e) => e.duplicate()).toList()),
    ),
  );
  Ride replaceEntry(Entry entry) => Ride(
    id: id,
    name: name,
    updatedAt: DateTime.now(),
    createdAt: createdAt,
    shufflePre: shufflePre,
    shufflePost: shufflePost,
    sections: sections.map(
      (k, v) => MapEntry(k, [
        for (final e in v)
          if (e.song.id == entry.song.id) entry else e,
      ]),
    ),
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    if (sample) 'sample': true,
    'shufflePre': shufflePre,
    'shufflePost': shufflePost,
    for (final kind in PlaylistKind.values)
      kind.name: sections[kind]!.map((e) => e.toJson()).toList(),
  };
  factory Ride.fromJson(Map<String, dynamic> m) => Ride(
    id: m['id'],
    name: m['name'],
    createdAt: DateTime.parse(m['createdAt']),
    updatedAt: DateTime.parse(m['updatedAt']),
    sample: m['sample'] == true,
    shufflePre: m['shufflePre'],
    shufflePost: m['shufflePost'],
    sections: {
      for (final kind in PlaylistKind.values)
        kind: (m[kind.name] as List).map((e) => Entry.fromJson(e)).toList(),
    },
  );
}

String _snapshot(Iterable<String> records) =>
    '{"format":"cycle-coach","version":2,"rides":[${records.join(',')}]}';

String encodeLibrary(List<Ride> rides) =>
    _snapshot(rides.map((r) => jsonEncode(r.toJson())));

/// A Ride and all its contents are immutable. Weak keys let removed classes
/// and their encodings be collected without keeping a second library alive.
class LibraryEncoder {
  final _cached = Expando<({String json, List<String> ids})>();

  String encode(List<Ride> rides) {
    final ids = <String>{};
    final records = <String>[];
    for (final ride in rides) {
      final record = _cached[ride] ??= (
        ids: _validatedIds(ride),
        json: jsonEncode(ride.toJson()),
      );
      _register(ids, record.ids);
      records.add(record.json);
    }
    return _snapshot(records);
  }
}

// Cross-class collisions must be checked even for cached placements.
void _register(Set<String> seen, List<String> ids) {
  for (final id in ids) {
    if (!seen.add(id)) throw const FormatException('Duplicate library ID.');
  }
}

List<String> _validatedIds(Ride ride) {
  if (ride.id.isEmpty || ride.name.trim().isEmpty || ride.entries.isEmpty) {
    throw const FormatException('Invalid class.');
  }
  final ids = [ride.id];
  for (final entry in ride.entries) {
    final song = entry.song;
    if (song.id.isEmpty ||
        song.title.trim().isEmpty ||
        song.duration.isNegative) {
      throw const FormatException('Invalid track.');
    }
    ids.add(song.id);
    final cueIds = <String>{};
    for (final c in entry.cues) {
      if (!cueIds.add(c.id) || c.title.trim().isEmpty || c.offset.isNegative) {
        throw const FormatException('Invalid cue.');
      }
    }
  }
  return ids;
}

List<Ride> decodeLibrary(String raw) {
  final m = jsonDecode(raw);
  if (m is! Map ||
      m['version'] != 2 ||
      m['format'] != 'cycle-coach' ||
      m['rides'] is! List) {
    throw const FormatException('Unsupported Cycle Coach backup.');
  }
  final rides = (m['rides'] as List).map((r) => Ride.fromJson(r)).toList();
  final ids = <String>{};
  for (final ride in rides) {
    _register(ids, _validatedIds(ride));
  }
  return List.unmodifiable(rides);
}

List<Ride> migrateLibrary(
  List<ClassModel> classes,
  Map<String, Song> songs,
  Map<String, List<CueCard>> cues,
) {
  List<Entry> convert(List<SongRef> refs) {
    final result = <Entry>[];
    for (final ref in [
      ...refs,
    ]..sort((a, b) => a.orderIndex.compareTo(b.orderIndex))) {
      final song =
          songs[ref.songId] ??
          Song(
            id: ref.songId,
            title: 'Missing track',
            artist: 'Relink in editor',
            duration: Duration.zero,
            source: 'missing',
          );
      result.add(
        Entry(
          song.copyWith(previewUrl: null),
          cues[ref.songId] ?? const [],
        ).duplicate(),
      );
    }
    return result;
  }

  return [
    for (final c in classes)
      Ride(
        id: c.id,
        name: c.name,
        createdAt: c.createdAt,
        updatedAt: c.updatedAt,
        shufflePre: c.shufflePre,
        shufflePost: c.shufflePost,
        sections: {
          PlaylistKind.pre: convert(c.prePlaylist),
          PlaylistKind.workout: convert(c.workoutPlaylist),
          PlaylistKind.post: convert(c.postPlaylist),
        },
      ),
  ];
}
