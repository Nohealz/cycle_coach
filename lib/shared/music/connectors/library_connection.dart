import 'dart:typed_data';

import '../../../features/classes/domain/ride.dart';
import 'music_connector.dart';

/// One stable connector for a whole session. A settings change must never
/// recreate the player. Read-only checks, picker results and playback commands
/// use the same access decision, including requests already in flight.
class LibraryConnection implements MusicConnector, DeviceLibrary, QueueAudio {
  LibraryConnection(this._platform, this._allowed);
  final MusicConnector _platform;
  bool _allowed;
  int _generation = 0;

  void updateAccess(bool allowed) {
    if (_allowed == allowed) return;
    _allowed = allowed;
    _generation++;
  }

  Future<T> _guard<T>(Future<T> Function() operation) async {
    if (!_allowed) throw const LibraryIssue('disconnected');
    final generation = _generation;
    try {
      final result = await operation();
      if (generation == _generation) return result;
    } catch (_) {
      if (generation == _generation) rethrow;
    }
    throw const LibraryIssue('disconnected');
  }

  @override
  bool get supported => _platform.supported;
  @override
  String get source => _platform.source;
  @override
  DeviceLibrary? get device => _platform.device == null ? null : this;
  @override
  bool get supportsQueue =>
      _platform is QueueAudio && (_platform as QueueAudio).supportsQueue;

  @override
  Future<LibraryAccess> status() => _allowed
      ? _guard(_platform.status)
      : Future.value(LibraryAccess.undetermined);
  @override
  Future<void> authorize() => _guard(_platform.authorize);
  @override
  Future<MusicPage> browse({
    String query = '',
    String? playlist,
    int offset = 0,
  }) => _guard(
    () => _platform.browse(query: query, playlist: playlist, offset: offset),
  );
  @override
  Future<bool> available(Entry track) =>
      _guard(() => _platform.available(track));
  @override
  Future<PickedSongs?> pick({required bool single}) =>
      _guard(() => _platform.device!.pick(single: single));
  @override
  Future<Uint8List?> artwork(String id, {String? librarySongId}) => _allowed
      ? _guard(
          () => _platform.device!.artwork(id, librarySongId: librarySongId),
        )
      : Future.value();
  @override
  Future<void> load(Entry track) => _guard(() => _platform.load(track));
  @override
  Future<void> loadQueue(
    List<Entry> tracks, {
    required int start,
    int? repeatFrom,
    required bool inClass,
  }) => _guard(
    () => (_platform as QueueAudio).loadQueue(
      tracks,
      start: start,
      repeatFrom: repeatFrom,
      inClass: inClass,
    ),
  );
  @override
  Future<void> disableRepeat() =>
      _guard(() => (_platform as QueueAudio).disableRepeat());
  @override
  Future<void> play() => _guard(_platform.play);
  @override
  Future<void> seek(Duration time) => _guard(() => _platform.seek(time));
  @override
  Future<PositionSample> position() => _guard(_platform.position);

  // Keep cleanup, device controls and the iOS permission settings reachable
  // even when no new library operation is permitted.
  @override
  Future<void> pause() => _platform.pause();
  @override
  Future<void> stop() => _platform.stop();
  @override
  Future<void> keepAwake(bool active) => _platform.keepAwake(active);
  @override
  Future<void> openSettings() => _platform.device!.openSettings();
}
