import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/music/connectors/apple_music_connector.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/services/apple_music_auth_service.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'fixtures.dart' show cue, track;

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
  final reference = {...row, 'seconds': 206.0};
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
      expect(picked.tracks.first.librarySongId, isNull);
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

  test(
    'MusicKit selections survive edits, cue previews and Start Workout',
    () async {
      const songId = 'i.song-31';
      const playlistId = 'p.playlist-71';
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        switch (call.method) {
          case 'browse':
            return {
              'tracks': [
                {...row, 'id': '0'},
                {...row, 'id': songId, 'rating': 'Clean'},
              ],
              'playlists': [],
              'more': false,
            };
          case 'artwork':
            expect(call.arguments['librarySongId'], songId);
            return null;
          case 'loadQueue':
            final entry = call.arguments['tracks'].single;
            expect(entry['librarySongId'], songId);
            expect(entry['libraryRating'], 'Clean');
            expect(entry['libraryPlaylistId'], playlistId);
            expect(
              call.arguments['inClass'],
              methods.where((m) => m == 'loadQueue').length == 2,
            );
            expect(call.arguments.containsKey('repeatFrom'), isFalse);
            return true;
          default:
            fail('Unexpected method: ${call.method}');
        }
      });
      final picked = (await music.browse(playlist: playlistId)).tracks.single;
      final edited = picked.withTheme('Hill').withCues([cue]).duplicate();
      final saved = Entry.fromJson(edited.toJson());
      expect(saved.recording?.rating, 'Clean');
      expect(saved.song.id, isNot(picked.song.id));
      await music.artwork(songId, librarySongId: saved.librarySongId);
      await music.load(saved);
      await music.loadQueue([saved], start: 0, inClass: true);
      expect(methods, ['browse', 'artwork', 'loadQueue', 'loadQueue']);
      final manual = Entry.fromJson(
        saved.withLibrarySongId('another').toJson(),
      );
      expect(manual.librarySongId, 'another');
      expect(manual.recording?.playlistId, isNull);
      expect(manual.recording?.rating, isNull);
      final other = saved.replacingSong(track('system'));
      expect(other.recording, isNull);
      expect(other.theme, 'Hill');
      expect(other.cues.single.title, cue.title);
    },
  );

  test(
    'queue failures identify the affected song even with preflight off',
    () async {
      final player = RidePlayer(
        music,
        [
          (kind: PlaylistKind.workout, entry: track('first')),
          (kind: PlaylistKind.workout, entry: track('second')),
        ],
        isSession: true,
        preferences: const Preferences().withValue(Pref.preflight, false),
      );
      addTearDown(player.dispose);
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        switch (call.method) {
          case 'status':
          case 'authorize':
            return 'authorized';
          case 'loadQueue':
            throw PlatformException(
              code: 'ambiguous',
              details: {
                'occurrence': 'second',
                'summary': 'Two matching copies.',
                'copies': [
                  {'id': 'recording', 'seconds': 240.0, 'playable': true},
                  {'id': '0', 'seconds': 240.0, 'playable': true},
                ],
              },
            );
          case 'available':
            if (call.arguments['id'] == 'second') {
              expect(call.arguments['librarySongId'], 'recording');
            }
            return true;
          case 'stop':
          case 'awake':
            return null;
          default:
            fail('Unexpected music command ${call.method}');
        }
      });
      await player.toggle();
      expect(player.reviewId, 'second');
      expect(player.issueFor('first'), isNull);
      expect(player.hasStarted, isFalse);
      expect(methods, isNot(contains('available')));
      Entry? saved;
      Future<void> save(Entry entry) async {
        saved = entry;
      }

      expect(await player.chooseCopy('second', '0', save), isFalse);
      expect(await player.chooseCopy('second', 'unknown', save), isFalse);
      expect(saved, isNull);
      expect(await player.chooseCopy('second', 'recording', save), isTrue);
      expect(saved!.song.id, 'second');
      expect(player.queue.first.entry.librarySongId, isNull);
      expect(player.queue.last.entry.librarySongId, 'recording');
      expect(player.reviewId, isNull);
      expect(methods, isNot(contains('play')));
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
    'class check uses the original song, preserves the reason and retries',
    () async {
      const saved = {
        'id': id,
        'title': 'good 4 u',
        'artist': 'Olivia Rodrigo',
        'album': 'SOUR',
        'seconds': 178.0,
      };
      String? issue;
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        switch (call.method) {
          case 'status':
            return 'authorized';
          case 'pick':
            return {
              'tracks': [saved],
              'skipped': 0,
            };
          case 'available':
            expect(call.arguments, saved);
            if (issue != null) throw PlatformException(code: issue);
            return true;
          case 'loadQueue':
            expect(
              call.arguments['tracks'].single,
              containsPair('title', 'good 4 u'),
            );
            return null;
          default:
            fail('Unexpected call ${call.method}');
        }
      });
      final song = (await music.pick(
        single: true,
      ))!.tracks.single.withTheme('Sprints');
      Future<Map<String, String>> check() =>
          checkTracks([song], music, requestAccess: false);
      for (final problem in {
        'no_match': 'No matching song',
        'different_recording': 'other versions',
        'ambiguous': 'Multiple copies',
        'unplayable': 'Song found',
        'lookup_failed': 'read the music library',
      }.entries) {
        issue = problem.key;
        expect((await check())[song.song.id], contains(problem.value));
      }
      issue = null;
      expect(await check(), isEmpty);
      expect(methods, isNot(contains('authorize')));
      expect(methods, isNot(contains('loadQueue')));
      await music.load(song);
      expect(song.theme, 'Sprints');
      expect(methods.last, 'loadQueue');
    },
  );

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
          case 'loadQueue':
            expect(call.arguments['tracks'].single['id'], id);
            expect(call.arguments['inClass'], isFalse);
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
    'iPhone sends one run with distinct occurrences for duplicate songs',
    () async {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => {
          'tracks': [row],
          'skipped': 0,
        },
      );
      final first = (await music.pick(single: true))!.tracks.single;
      final next = first.duplicate().withTheme('Second interval');
      final firstRow = {...reference, 'occurrence': first.song.id};
      final nextRow = {...reference, 'occurrence': next.song.id};
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        if (call.method == 'disableRepeat') return null;
        if (call.method == 'loadQueue') {
          expect(call.arguments, {
            'tracks': [firstRow, nextRow],
            'start': 1,
            'repeatFrom': 0,
            'inClass': true,
          });
          return null;
        }
        if (call.method == 'position') {
          return {
            'seconds': 11.25,
            'occurrence': next.song.id,
            'playing': true,
            'ended': false,
          };
        }
        fail('Unexpected call ${call.method}');
      });
      await music.loadQueue(
        [first, next],
        start: 1,
        repeatFrom: 0,
        inClass: true,
      );
      final sample = await music.position();
      expect(sample.occurrence, next.song.id);
      expect(sample.position.inMilliseconds, 11250);
      await music.disableRepeat();
      expect(methods, ['loadQueue', 'position', 'disableRepeat']);
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'loadQueue');
        expect(call.arguments['repeatFrom'], 1);
        expect(call.arguments['tracks'], [firstRow, nextRow]);
        return null;
      });
      await music.loadQueue(
        [first, next],
        start: 0,
        inClass: true,
        repeatFrom: 1,
      );
      await expectLater(
        music.loadQueue([first], start: 0, inClass: true, repeatFrom: 1),
        throwsA(isA<LibraryIssue>()),
      );
    },
  );
}
