import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/models/song.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';

/// Measures rehearsal time from a monotonic clock. Changing speed between
/// samples never multiplies the time already played.
class PreviewClock {
  PreviewClock(this._elapsed);
  final Duration Function() _elapsed;
  Duration _base = Duration.zero, _anchor = Duration.zero;
  int _speed = 1;
  int get speed => _speed;
  set speed(int value) {
    if (value < 1) throw ArgumentError.value(value);
    final current = _elapsed();
    _base += (current - _anchor) * _speed;
    _anchor = current;
    _speed = value;
  }

  Duration now() => _base + (_elapsed() - _anchor) * _speed;
}

/// Fictional metadata only. Keys are permanent library references. Each pick
/// creates a new placement with its own cue list.
const _songs = {
  'arc': ('Morning Arc', 'Lumi Vale', 203),
  'wheels': ('Silver Wheels', 'Tide Assembly', 238),
  'glow': ('Afterglow Avenue', 'Nila West', 185),
  'ori': ('Origami Miles', 'Soft Circuit', 249),
  'pines': ('Through the Pines', 'Tide Assembly', 287),
  'dash': ('Dash to Dawn', 'Vale & Koi', 172),
  'ladder': ('Ladder of Light', 'Maris Grey', 343),
  'coast': ('The Coast Below', 'Lumi Vale', 215),
  'vapor': ('Vapor Trails', 'Paper Motor', 221),
  'sol': ('Solar Glass', 'Nila West', 196),
  'lift': ('Lift the Horizon', 'Peak Current', 254),
  'tunnel': ('Tunnel Bloom', 'Soft Circuit', 188),
  'ridge': ('Ridgeline (Long Ascent Mix)', 'Maris Grey', 429),
  'pearls': ('Pearls of Rain', 'Nila West', 229),
  'spark': ('Static Spark', 'Peak Current', 167),
  'friday': ('Friday Lights', 'Vale & Koi', 242),
  'clay': ('Red Clay Road', 'Paper Motor', 328),
  'bay': ('Blue Hour Bay', 'Lumi Vale', 276),
  'pulse': ('Pulse Garden', 'Soft Circuit', 206),
  'neon': ('Neon Summit', 'Peak Current', 314),
  'quiet': ('Quiet Reservoir', 'Maris Grey', 193),
  'turn': ('The Last Turn', 'Paper Motor', 214),
  'sun': ('Sun on the Spokes', 'Tide Assembly', 261),
  'cross': ('Cross Town Relay', 'Vale & Koi', 234),
  'amber': ('Amber Drift', 'Lumi Vale', 246),
  'high': ('High Pass', 'Peak Current', 318),
  'canal': ('Canal at Dusk', 'Soft Circuit', 211),
  'signal': ('Signal in the Fog', 'Paper Motor', 255),
  'ice': ('Icefield Air', 'Maris Grey', 201),
  'motion': ('Slow Motion Sky', 'Nila West', 198),
};
const _playlists = {
  'Warm-up spins': ['arc', 'glow', 'wheels', 'sun', 'ori'],
  'Climbs & endurance': [
    'pines',
    'ladder',
    'lift',
    'clay',
    'ridge',
    'high',
    'neon',
  ],
  'Sprint intervals': [
    'dash',
    'vapor',
    'sol',
    'tunnel',
    'spark',
    'friday',
    'pulse',
    'turn',
    'cross',
    'signal',
  ],
  'Cool down': [
    'coast',
    'pearls',
    'bay',
    'quiet',
    'amber',
    'canal',
    'ice',
    'motion',
  ],
};

class PreviewLibrary implements MusicConnector, SectionAudio {
  @override
  bool get canFade => true;
  @override
  Future<void> fadeOut(Duration duration) => Future<void>.delayed(duration);

  PreviewLibrary(
    this.clock, {
    this.sampleCopies = false,
    this.sampleVersions = false,
  });
  final bool sampleCopies, sampleVersions;
  static const _versions = {'arc-Clean': 'Clean', 'arc-Explicit': 'Explicit'};
  static (String, String, int)? _metadata(String? id) =>
      _songs[_versions.containsKey(id) ? 'arc' : id];
  final PreviewClock clock;
  bool access = true;
  bool _connected = false;
  @override
  DeviceLibrary? get device => null;
  @override
  Future<LibraryAccess> status() async => !access
      ? LibraryAccess.denied
      : _connected
      ? LibraryAccess.authorized
      : LibraryAccess.undetermined;
  static const pageSize = 12;
  @override
  bool get supported => true;
  @override
  String get source => 'preview';
  @override
  Future<void> authorize() async {
    if (!access) throw const LibraryIssue('denied');
    _connected = true;
  }

  @override
  Future<MusicPage> browse({
    String query = '',
    String? playlist,
    int offset = 0,
  }) async {
    await authorize();
    final term = query.trim().toLowerCase();
    final ids = playlist == null
        ? _songs.keys
        : (_playlists[playlist] ?? const <String>[]);
    final results = ids
        .expand((id) => sampleVersions && id == 'arc' ? _versions.keys : [id])
        .where((id) {
          final (title, artist, _) = _metadata(id)!;
          return title.toLowerCase().contains(term) ||
              artist.toLowerCase().contains(term);
        })
        .skip(offset)
        .take(pageSize + 1)
        .toList();
    return (
      tracks: results.take(pageSize).map((id) {
        final (title, artist, seconds) = _metadata(id)!;
        final rating = _versions[id];
        return Entry(
          Song(
            album: rating == null ? null : 'Daybreak',
            id: newId(),
            title: title,
            artist: artist,
            duration: Duration(seconds: seconds),
            source: source,
            appleMusicId: id,
          ),
          const [],
          '',
          rating == null
              ? null
              : MusicKitSelection(id, playlistId: playlist, rating: rating),
        );
      }).toList(),
      playlists: [for (final name in _playlists.keys) (id: name, name: name)],
      nextOffset: results.length > pageSize ? offset + pageSize : null,
    );
  }

  Duration? _length;
  Duration _base = Duration.zero;
  Duration? _startedAt;
  @override
  Future<bool> available(Entry track) async {
    final id = track.song.appleMusicId;
    if (!access || track.song.source != source || _metadata(id) == null) {
      return false;
    }
    if (_versions.containsKey(id)) return track.librarySongId == id;
    if (sampleCopies && id == 'arc') {
      final copies = [
        for (final rating in ['Clean', 'Explicit', 'Unrated'])
          LibraryCopy(
            id: 'arc-$rating',
            album: 'Daybreak',
            duration: track.song.duration,
            rating: rating,
            playable: rating != 'Unrated',
          ),
      ];
      if (!copies.any((e) => e.playable && e.id == track.librarySongId)) {
        throw LibraryIssue(
          'ambiguous',
          summary: 'Silent example with three fictional recordings.',
          copies: copies,
        );
      }
    }
    return true;
  }

  @override
  Future<void> load(Entry track) async {
    if (!await available(track)) throw StateError('Missing preview track');
    _length = track.song.duration;
    _base = Duration.zero;
    _startedAt = null;
  }

  @override
  Future<void> play() async {
    await authorize();
    if (_length == null) throw StateError('No preview track loaded');
    _startedAt ??= clock.now();
  }

  @override
  Future<void> pause() async {
    _base = (await position()).position;
    _startedAt = null;
  }

  @override
  Future<void> seek(Duration time) async {
    _base = time;
    if (_startedAt != null) _startedAt = clock.now();
  }

  @override
  Future<PositionSample> position() async {
    await authorize();
    final length = _length;
    if (length == null) throw StateError('No preview track loaded');
    final position = _startedAt == null
        ? _base
        : _base + (clock.now() - _startedAt!);
    final ended = position >= length;
    return (
      position: ended ? length : position,
      playing: !ended && _startedAt != null,
      ended: ended,
      occurrence: null,
    );
  }

  @override
  Future<void> stop() async {
    _startedAt = null;
    _length = null;
  }

  @override
  Future<void> keepAwake(bool active) async {}
}
