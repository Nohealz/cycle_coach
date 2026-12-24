import 'dart:async';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'package:cycle_coach/shared/models/song.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';

const cue = CueCard(id: 'cue', title: 'Climb', offset: Duration(seconds: 45));
Entry track(String id) => Entry(
  Song(
    id: id,
    source: 'apple-ios',
    appleMusicId: id,
    title: 'Track $id',
    artist: 'Test',
    duration: const Duration(minutes: 4),
  ),
  [cue],
);
Ride ride(String id) => Ride(
  id: id,
  name: 'Ride $id',
  createdAt: DateTime(2025),
  updatedAt: DateTime(2025),
  sections: {
    PlaylistKind.workout: [track('A$id'), track('B$id')],
    PlaylistKind.post: [track('C$id')],
  },
);

class FakeMusic implements MusicConnector {
  @override
  bool supported = true;
  @override
  String source = 'apple-ios';
  @override
  DeviceLibrary? device;
  bool granted = false;
  final checked = <String>[];
  final unavailable = <String>{};
  int requests = 0;
  Completer<void>? availabilityDelay;
  @override
  Future<LibraryAccess> status() async => denied
      ? LibraryAccess.denied
      : granted
      ? LibraryAccess.authorized
      : LibraryAccess.undetermined;
  String? current;
  bool playing = false,
      awake = false,
      ended = false,
      denied = false,
      failLoad = false;
  int seconds = 42;
  Completer<PositionSample>? delay;
  final calls = <String>[];
  @override
  Future<void> authorize() async {
    requests++;
    if (denied) throw StateError('denied');
  }

  @override
  Future<bool> available(Entry e) async {
    checked.add(e.song.id);
    if (availabilityDelay != null) await availabilityDelay!.future;
    return !failLoad && !unavailable.contains(e.song.id);
  }

  @override
  Future<MusicPage> browse({
    String query = '',
    String? playlist,
    int offset = 0,
  }) async => (
    tracks: [track('A'), track('B')],
    playlists: [(id: '1', name: 'My playlist')],
    nextOffset: null,
  );
  @override
  Future<void> load(Entry e) async {
    if (failLoad) throw StateError('unavailable');
    current = e.song.appleMusicId;
    ended = false;
    calls.add('load $current');
  }

  @override
  Future<void> play() async {
    playing = true;
    calls.add('play');
  }

  @override
  Future<void> pause() async {
    playing = false;
    calls.add('pause');
  }

  @override
  Future<void> seek(Duration t) async {
    seconds = t.inSeconds;
    calls.add('seek $seconds');
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    playing = false;
    current = null;
  }

  @override
  Future<PositionSample> position() async {
    if (delay != null) return delay!.future;
    return (
      position: Duration(seconds: seconds),
      playing: playing,
      ended: ended,
      occurrence: null,
    );
  }

  @override
  Future<void> keepAwake(bool active) async {
    awake = active;
  }
}
