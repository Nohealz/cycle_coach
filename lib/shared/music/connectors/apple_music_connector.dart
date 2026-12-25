import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:cycle_coach/shared/services/apple_music_auth_service.dart';
import 'package:cycle_coach/shared/models/song.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'apple_music_native_adapter.dart'
    if (dart.library.js_interop) 'apple_music_web_adapter.dart';
import 'music_connector.dart';

class AppleMusicConnector implements MusicConnector, DeviceLibrary, QueueAudio {
  AppleMusicConnector(this.auth, {this.invoke = invokeMusic});
  final AppleMusicAuthService auth;
  final Future<dynamic> Function(String, Map<String, dynamic>) invoke;
  @override
  bool get supported => kIsWeb
      ? tokenEndpoint.isNotEmpty
      : defaultTargetPlatform == TargetPlatform.iOS;
  @override
  String get source => kIsWeb ? 'apple-web' : 'apple-ios';
  @override
  DeviceLibrary? get device => !kIsWeb && supported ? this : null;

  Future<dynamic> _call(
    String method,
    Map<String, dynamic> args, {
    int? seconds = 15,
  }) async {
    try {
      final result = invoke(method, args);
      if (seconds == null) return await result;
      return await result.timeout(Duration(seconds: seconds));
    } on MissingPluginException {
      throw const LibraryIssue('bridge');
    } on PlatformException catch (error) {
      final details = error.details;
      if (kIsWeb || details is! Map) throw LibraryIssue(error.code);
      throw LibraryIssue(
        error.code,
        summary: details['summary'] as String?,
        occurrence: details['occurrence'] as String?,
        copies: _copies(details['copies']),
      );
    } on TimeoutException {
      throw const LibraryIssue('timeout');
    }
  }

  List<LibraryCopy> _copies(Object? raw) {
    if (raw is! List) return const [];
    final copies = <LibraryCopy>[];
    for (final item in raw.whereType<Map>()) {
      final seconds = item['seconds'];
      final id = item['id'];
      if (id is! String ||
          seconds is! num ||
          !seconds.isFinite ||
          seconds <= 0) {
        continue;
      }
      final date = item['added'];
      copies.add(
        LibraryCopy(
          id: id,
          album: _label(item['album'], 'Unknown album'),
          rating: _label(item['rating'], 'Unrated'),
          duration: Duration(milliseconds: (seconds * 1000).round()),
          playable: item['playable'] == true && id.isNotEmpty && id != '0',
          added: date is num && date.isFinite && date > 0
              ? DateTime.fromMillisecondsSinceEpoch((date * 1000).round())
              : null,
        ),
      );
    }
    return List.unmodifiable(copies);
  }

  @override
  Future<LibraryAccess> status() async {
    if (!supported) throw const LibraryIssue('bridge');
    final value = await _call('status', {});
    return LibraryAccess.values.firstWhere(
      (s) => s.name == value,
      orElse: () => throw const LibraryIssue('bridge'),
    );
  }

  @override
  Future<void> authorize() async {
    if (!supported) throw const LibraryIssue('bridge');
    if (kIsWeb) {
      final token = await auth.developerToken();
      final config = <String, String>{'token': token};
      try {
        final info = await PackageInfo.fromPlatform();
        config['build'] = info.buildNumber.isEmpty
            ? info.version
            : info.buildNumber;
      } catch (_) {
        // The library should still open if a web host omits version.json.
      }
      await _call('configure', config, seconds: 20);
    }
    final access = await _call('authorize', {}, seconds: 120);
    if (!kIsWeb && access != 'authorized') {
      throw LibraryIssue(access is String ? access : 'bridge');
    }
  }

  String _label(Object? raw, String fallback) {
    if (raw is! String || raw.trim().isEmpty) return fallback;
    return raw.trim();
  }

  List<Entry> _tracks(List rows, {bool musicKit = false, String? playlist}) {
    final tracks = <Entry>[];
    for (final m in rows) {
      final seconds = m['seconds'];
      final id = m['id'];
      if (seconds is! num ||
          !seconds.isFinite ||
          seconds.round() <= 0 ||
          id is! String ||
          id.trim().isEmpty ||
          (musicKit && id == '0')) {
        continue;
      }
      final song = Song(
        id: newId(),
        title: _label(m['title'], 'Untitled'),
        artist: _label(m['artist'], 'Unknown artist'),
        album: m['album'] as String?,
        source: source,
        appleMusicId: id,
        duration: Duration(seconds: seconds.round()),
      );
      // A built-in iOS row already identifies a MusicKit song. Apple's
      // system picker instead returns a MediaPlayer persistent ID.
      final selection = musicKit
          ? MusicKitSelection(
              id,
              playlistId: playlist,
              rating: m['rating'] as String?,
            )
          : null;
      tracks.add(Entry(song, const [], '', selection));
    }
    return tracks;
  }

  @override
  Future<PickedSongs?> pick({required bool single}) async {
    // A person may spend several minutes in the system picker.
    final result = await _call('pick', {'single': single}, seconds: null);
    if (result == null) return null;
    final rows = result['tracks'] as List;
    final tracks = _tracks(rows);
    return (
      tracks: tracks,
      skipped: (result['skipped'] as int) + rows.length - tracks.length,
    );
  }

  @override
  Future<void> openSettings() async {
    await _call('settings', {});
  }

  @override
  Future<Uint8List?> artwork(String id, {String? librarySongId}) async =>
      await _call('artwork', {
            'id': id,
            if (librarySongId != null) 'librarySongId': librarySongId,
          })
          as Uint8List?;

  @override
  Future<MusicPage> browse({
    String query = '',
    String? playlist,
    int offset = 0,
  }) async {
    final result = await _call('browse', {
      'query': query,
      'playlist': playlist,
      'offset': offset,
    }, seconds: 30);
    return (
      tracks: _tracks(
        result['tracks'] as List,
        musicKit: !kIsWeb,
        playlist: playlist,
      ),
      playlists: [
        for (final list in result['playlists'] as List)
          (
            id: list['id'] as String,
            name: _label(list['name'], 'Untitled playlist'),
          ),
      ],
      // Offset counts source rows, including entries filtered out above.
      nextOffset: result['more'] == true ? offset + (kIsWeb ? 25 : 50) : null,
    );
  }

  // Every preflight, cue preview, live queue and transition uses this reference.
  Map<String, Object> _reference(Entry entry) {
    final song = entry.song;
    return {
      'id': trackId(entry) ?? (throw const LibraryIssue('missing')),
      if (!kIsWeb) ...{
        if (entry.recording case final selection?) ...{
          'librarySongId': selection.id,
          if (selection.rating case final rating?) 'libraryRating': rating,
          if (selection.playlistId case final playlistId?)
            'libraryPlaylistId': playlistId,
        },
        'title': song.title,
        'artist': song.artist,
        'album': song.album ?? '',
        'seconds': song.duration.inMilliseconds / 1000,
      },
    };
  }

  @override
  Future<bool> available(Entry e) async =>
      supported &&
      trackId(e) != null &&
      await _call('available', _reference(e)) == true;
  @override
  bool get supportsQueue => !kIsWeb && supported;

  List<Map<String, Object>> _rows(List<Entry> tracks) {
    if (!supportsQueue || tracks.isEmpty) throw const LibraryIssue('missing');
    return [
      for (final e in tracks) {..._reference(e), 'occurrence': e.song.id},
    ];
  }

  @override
  Future<void> disableRepeat() async {
    await _call('disableRepeat', {});
  }

  @override
  Future<bool> transitionToWorkout(List<Entry> tracks, Duration fade) async =>
      await _call('startWorkout', {
        'tracks': _rows(tracks),
        'seconds': fade.inMilliseconds / 1000,
      }, seconds: 60) ==
      true;

  @override
  Future<void> loadQueue(
    List<Entry> tracks, {
    required int start,
    required bool repeat,
    required bool inClass,
  }) async {
    if (start < 0 || start >= tracks.length) {
      throw const LibraryIssue('missing');
    }
    await _call('loadQueue', {
      'tracks': _rows(tracks),
      'start': start,
      'repeat': repeat,
      'inClass': inClass,
    }, seconds: 60);
  }

  @override
  Future<void> load(Entry e) async {
    if (kIsWeb) {
      final id = trackId(e);
      if (id == null) throw const LibraryIssue('missing');
      await _call('load', {'id': id}, seconds: 30);
    } else {
      await loadQueue([e], start: 0, repeat: false, inClass: false);
    }
  }

  @override
  Future<void> play() async {
    await _call('play', {});
  }

  @override
  Future<void> pause() async {
    await _call('pause', {});
  }

  @override
  Future<void> stop() async {
    await _call('stop', {});
  }

  @override
  Future<void> seek(Duration time) async {
    await _call('seek', {'seconds': time.inMilliseconds / 1000});
  }

  @override
  Future<PositionSample> position() async {
    final m = await _call('position', {}, seconds: 4);
    return (
      position: Duration(milliseconds: ((m['seconds'] as num) * 1000).round()),
      playing: m['playing'] == true,
      ended: m['ended'] == true,
      occurrence: m['occurrence'] as String?,
    );
  }

  @override
  Future<void> keepAwake(bool active) async {
    if (kIsWeb || supported) await _call('awake', {'active': active});
  }
}
