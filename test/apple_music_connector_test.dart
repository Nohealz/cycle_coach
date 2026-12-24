import 'package:cycle_coach/shared/music/connectors/apple_music_connector.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/services/apple_music_auth_service.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('cycle_coach/apple_music');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const id = '18446744073709551323';
  const row = {
    'id': id,
    'title': 'Arc',
    'artist': 'Test',
    'album': 'Day One',
    'seconds': 205.8,
  };
  late AppleMusicConnector music;
  final methods = <String>[];
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final client = MockClient(
      (_) => fail('Native library must never request a web developer token'),
    );
    addTearDown(client.close);
    music = AppleMusicConnector(AppleMusicAuthService(client));
    methods.clear();
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'authorization is explicit and missing or denied channels are actionable',
    () async {
      expect(music.device, same(music));
      await expectLater(
        music.status(),
        throwsA(isA<LibraryIssue>().having((e) => e.code, 'code', 'bridge')),
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        return call.method == 'status' ? 'undetermined' : 'denied';
      });
      expect(await music.status(), LibraryAccess.undetermined);
      expect(methods, ['status']);
      await expectLater(
        music.authorize(),
        throwsA(isA<LibraryIssue>().having((e) => e.code, 'code', 'denied')),
      );
      expect(methods, ['status', 'authorize']);
    },
  );

  test(
    'device results preserve unsigned IDs, order, artwork and picker cancellation',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        switch (call.method) {
          case 'authorize':
            return 'authorized';
          case 'pick':
            if (call.arguments['single'] == true) return null;
            return {
              'tracks': [
                row,
                {...row, 'seconds': 0.0},
                {...row, 'id': '77'},
              ],
              'skipped': 1,
            };
          case 'browse':
            expect(call.arguments['playlist'], '35');
            expect(call.arguments['offset'], 50);
            return {
              'tracks': [row],
              'playlists': [],
              'more': true,
            };
          case 'artwork':
            return Uint8List.fromList([7, 8]);
          case 'settings':
            return null;
          default:
            fail('Unexpected call: ${call.method}');
        }
      });
      await music.authorize();
      expect(await music.device!.pick(single: true), isNull);
      final picked = (await music.device!.pick(single: false))!;
      expect(picked.skipped, 2);
      expect(picked.tracks.map((e) => e.song.appleMusicId), [id, '77']);
      final page = await music.browse(playlist: '35', offset: 50);
      expect(page.nextOffset, 100);
      final song = page.tracks.single.song;
      expect(song.appleMusicId, id);
      expect(song.album, 'Day One');
      expect(song.duration.inSeconds, 206);
      expect(song.id, isNot(picked.tracks.first.song.id));
      expect(await music.device!.artwork(id), [7, 8]);
      await music.device!.openSettings();
      expect(methods, [
        'authorize',
        'pick',
        'pick',
        'browse',
        'artwork',
        'settings',
      ]);
    },
  );

  test('incomplete library metadata still yields usable song labels', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        'tracks': [
          {'id': id, 'title': '  ', 'seconds': 150},
          {...row, 'seconds': double.nan},
        ],
        'playlists': [
          {'id': '35', 'name': null},
        ],
        'more': false,
      },
    );
    final page = await music.browse();
    expect(page.tracks.single.song.title, 'Untitled');
    expect(page.tracks.single.song.artist, 'Unknown artist');
    expect(page.playlists.single.name, 'Untitled playlist');
  });

  test(
    'real channel contract drives the ride clock and reports track-specific failures',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        switch (call.method) {
          case 'authorize':
            return 'authorized';
          case 'pick':
            return {
              'tracks': [row],
              'skipped': 0,
            };
          case 'load':
            expect(call.arguments['id'], id);
            return null;
          case 'play':
          case 'stop':
          case 'awake':
            return null;
          case 'seek':
            expect(call.arguments['seconds'], 62.5);
            return null;
          case 'position':
            if (methods.where((e) => e == 'position').length == 1) {
              return {'seconds': 62.75, 'playing': true, 'ended': false};
            }
            throw PlatformException(code: 'prepare_failed');
          default:
            fail('Unexpected call: ${call.method}');
        }
      });
      final track = (await music.pick(single: true))!.tracks.single;
      final player = RidePlayer(music, [
        (kind: PlaylistKind.workout, entry: track),
      ]);
      addTearDown(player.dispose);
      await player.toggle();
      await player.seek(const Duration(milliseconds: 62500));
      await player.sample();
      expect(player.position.inMilliseconds, 62750);
      await player.sample();
      expect(player.playing, isFalse);
      expect(player.error, contains('downloading'));
      expect(methods, contains('stop'));
    },
  );
  test(
    'iOS queue requires opt-in and gain changes only apply to local playback',
    () async {
      final loads = <bool>[];
      final classes = <bool>[];
      final fades = <int>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'pick':
            return {
              'tracks': [row],
              'skipped': 0,
            };
          case 'load':
            loads.add(call.arguments['background'] as bool);
            classes.add(call.arguments['inClass'] as bool);
            return loads.length == 1 ? 'local' : null;
          case 'fade':
            fades.add(call.arguments['milliseconds'] as int);
            return null;
          case 'stop':
            return null;
          default:
            fail('Unexpected call: ${call.method}');
        }
      });
      final track = (await music.pick(single: true))!.tracks.single;
      await music.load(track);
      expect(music.canFade, true);
      await music.fadeOut(const Duration(seconds: 3));
      await music.stop();
      expect(music.canFade, false);
      music.useBackgroundPlayback(true, inClass: true);
      await music.load(track);
      expect(music.canFade, false);
      await music.fadeOut(const Duration(seconds: 3));
      expect(loads, [false, true]);
      expect(classes, [false, true]);
      expect(fades, [3000]);
    },
  );
}
