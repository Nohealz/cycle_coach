import 'dart:typed_data';
import 'package:cycle_coach/features/classes/domain/ride.dart';

typedef MusicPage = ({
  List<Entry> tracks,
  List<({String id, String name})> playlists,
  int? nextOffset,
});
typedef PositionSample = ({
  Duration position,
  bool playing,
  bool ended,
  String? occurrence,
});

/// Queue a contiguous run in the OS so playback can advance without Dart.
abstract interface class QueueAudio {
  bool get supportsQueue;
  Future<void> disableRepeat();

  /// Request a transition from the live entry, or return false when the
  /// platform requires a direct switch.
  Future<bool> transitionToWorkout(List<Entry> tracks, Duration fade);
  Future<void> loadQueue(
    List<Entry> tracks, {
    required int start,
    required bool repeat,
    required bool inClass,
  });
}

enum LibraryAccess { undetermined, authorized, denied, restricted }

class LibraryCopy {
  const LibraryCopy({
    required this.id,
    required this.album,
    required this.duration,
    required this.rating,
    required this.playable,
    this.added,
  });
  final String id, album, rating;
  final Duration duration;
  final bool playable;
  final DateTime? added;
}

class LibraryIssue implements Exception {
  const LibraryIssue(
    this.code, {
    this.summary,
    this.occurrence,
    this.copies = const [],
  });
  final String code;
  final String? summary, occurrence;
  final List<LibraryCopy> copies;
  bool get canChoose => copies.any((copy) => copy.playable);

  // A copy can stop responding between discovery and confirmation. Offer
  // other matches without silently selecting a substitute.
  LibraryIssue afterSelection(
    LibraryIssue original,
    String copyId,
    String songId,
  ) {
    return LibraryIssue(
      code,
      summary: summary ?? 'Could not verify the selected copy.',
      occurrence: songId,
      copies: copies.isNotEmpty
          ? copies
          : original.copies
                .where((copy) => copy.id != copyId || !isTrackIssue)
                .toList(),
    );
  }

  bool get isTrackIssue => const {
    'no_match',
    'different_recording',
    'ambiguous',
    'selection_missing',
    'unplayable',
  }.contains(code);

  String get message => switch (code) {
    'denied' || 'undetermined' =>
      'Allow Media & Apple Music in Settings to use your library.',
    'restricted' => 'Music access is restricted on this device.',
    'settings_unavailable' => 'Open Settings and find Cycle Coach under Apps.',
    'browse_failed' =>
      'Could not load your Music library. Refresh it or try the iPhone picker.',
    'picker_unavailable' =>
      'The iPhone picker could not open. Choose songs below instead.',
    'disconnected' =>
      'Reconnect your library in Settings or use silent rehearsal.',
    'missing' =>
      'This track is missing. Replace it with a song in your library.',
    'no_match' =>
      'No matching song on this iPhone. Use Replace track in Edit class.',
    'different_recording' =>
      'Only other versions matched. Choose the recording with Replace track.',
    'ambiguous' =>
      canChoose
          ? 'Multiple copies match. Choose a copy before playing.'
          : 'Multiple copies match, but none can be selected. Check class for details.',
    'selection_missing' =>
      canChoose
          ? 'Your chosen copy is missing. Choose another copy.'
          : 'Your chosen copy is missing. Replace this track in Edit class.',
    'unplayable' =>
      canChoose
          ? 'This copy is unavailable. Choose another copy.'
          : 'Song found, but playback is unavailable. Try playing it in Music.',
    'lookup_failed' =>
      'Couldn’t read the music library. Open Music, then retry Check class.',
    'focus' =>
      'Focus shortcut did not finish. Check Focus in Control Center, then tap Play to continue manually.',
    'prepare_failed' =>
      'Open this song in Music and check that it plays. Try downloading it before class.',
    'changed' =>
      'The playing track changed. Tap Play to reload the class track.',
    'bridge' =>
      'The music connection is unavailable in this build. Check for an app update.',
    'timeout' =>
      'Music took too long to respond. Check your connection and retry.',
    _ => 'Could not open your music library. Check access and try again.',
  };
}

typedef PickedSongs = ({List<Entry> tracks, int skipped});

abstract interface class DeviceLibrary {
  Future<PickedSongs?> pick({required bool single});
  Future<void> openSettings();
  Future<Uint8List?> artwork(String id, {String? librarySongId});
}

/// A connector can fade its own audio. Never use a system or route volume here.
abstract interface class SectionAudio {
  bool get canFade;
  Future<void> fadeOut(Duration duration);
}

/// Only the active connector may resolve its own library references. A song
/// can never fall through to an ID belonging to another provider.
extension MusicIdentity on MusicConnector {
  bool get supportsLibraryCopies =>
      source == 'apple-ios' || source == 'preview';

  String get displayName => switch (source) {
    'preview' => 'Test library',
    'spotify' => 'Spotify',
    _ => 'Apple Music',
  };

  String? trackId(Entry entry) {
    final song = entry.song;
    if (source != song.source) return null;
    final id = switch (source) {
      'spotify' => song.spotifyId,
      'apple-ios' || 'apple-web' || 'preview' => song.appleMusicId,
      _ => null,
    };
    return id == null || id.trim().isEmpty ? null : id;
  }
}

abstract interface class MusicConnector {
  DeviceLibrary? get device;
  Future<LibraryAccess> status();
  bool get supported;
  String get source;
  Future<void> authorize();
  Future<MusicPage> browse({
    String query = '',
    String? playlist,
    int offset = 0,
  });
  Future<bool> available(Entry track);
  Future<void> load(Entry track);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration time);
  Future<void> stop();
  Future<PositionSample> position();
  Future<void> keepAwake(bool active);
}
