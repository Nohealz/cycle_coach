import 'dart:async';
import 'package:cycle_coach/shared/music/connectors/apple_music_connector.dart';
import 'package:cycle_coach/shared/music/connectors/library_connection.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/services/apple_music_auth_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'fixtures.dart';

void main() {
  test(
    'no platform reads before agreement, including queue, device artwork and picker',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final calls = <String>[];
      final http = MockClient((_) => fail('Unexpected request'));
      addTearDown(http.close);
      final raw = AppleMusicConnector(
        AppleMusicAuthService(http),
        invoke: (method, args) async {
          calls.add(method);
          return null;
        },
      );
      final music = LibraryConnection(raw, false);
      expect(music.supportsQueue, isTrue);
      expect(await music.status(), LibraryAccess.undetermined);
      expect(await music.device!.artwork('item'), isNull);
      final item = track('one');
      for (final attempt in <Future<dynamic> Function()>[
        music.authorize,
        () => music.browse(),
        () => music.available(item),
        () => music.device!.pick(single: true),
        () => music.load(item),
        () => music.loadQueue([item], start: 0, inClass: true),
        music.play,
        () => music.seek(Duration.zero),
        music.position,
      ]) {
        await expectLater(
          attempt(),
          throwsA(
            isA<LibraryIssue>().having((e) => e.code, 'code', 'disconnected'),
          ),
        );
      }
      expect(calls, isEmpty);
      await music.stop();
      expect(calls, ['stop']);
    },
  );

  test('late matching results are discarded even after reconnect', () async {
    final platform = FakeMusic()..availabilityDelay = Completer<void>();
    final music = LibraryConnection(platform, true);
    final pending = music.available(track('A'));
    music.updateAccess(false);
    music.updateAccess(true);
    platform.availabilityDelay!.complete();
    await expectLater(pending, throwsA(isA<LibraryIssue>()));
    expect(await music.available(track('A')), isTrue);
  });
}
