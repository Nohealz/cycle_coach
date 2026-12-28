import 'dart:convert';
import 'package:cycle_coach/shared/music/music_terms.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<PreferenceStore> open() async {
  final store = PreferenceStore();
  addTearDown(store.dispose);
  await store.ready;
  return store;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('offline texts describe synchronization and omit internal notes', () {
    expect(musicSummary, hasLength(4));
    expect(musicTerms, hasLength(6));
    expect(musicTerms[3].$2, contains('current position'));
    for (final (_, body) in [...musicTerms, ...privacySections]) {
      expect(
        body,
        isNot(matches(r'\*\*|\[|Internal review|independent timer')),
      );
    }
  });

  test(
    'past approval, bad records and unknown revisions cannot enable access',
    () async {
      const validDate = '2026-01-02T13:01:00.000Z';
      for (final data in [
        null,
        'broken',
        {'revision': musicTermsRevision, 'acceptedAt': 'yesterday'},
        {'revision': musicTermsRevision, 'acceptedAt': 42},
        {'revision': musicTermsRevision - 1, 'acceptedAt': validDate},
        {'revision': musicTermsRevision + 1, 'acceptedAt': validDate},
      ]) {
        SharedPreferences.setMockInitialValues({
          PreferenceStore.key: jsonEncode({
            'disconnected': false,
            'musicTerms': data,
          }),
        });
        final store = await open();
        expect(store.current.musicAcceptedAt, isNull);
        expect(store.current.musicAllowed, isFalse);
      }
    },
  );

  test(
    'acceptance, local disconnect and withdrawal have distinct lifetimes',
    () async {
      final store = await open();
      expect(store.current.musicAllowed, isFalse);
      await store.acceptMusicTerms();
      final date = store.current.musicAcceptedAt!;
      expect(date.isUtc, isTrue);
      expect(store.current.musicAllowed, isFalse);
      await store.set(Pref.disconnected, false);
      await Future.wait([store.acceptMusicTerms(), store.set(Pref.dim, true)]);
      await store.reset();
      final next = await open();
      expect(next.current.musicAcceptedAt, date);
      expect(next.current.musicAllowed, isTrue);
      expect(next.current.get(Pref.dim), isFalse);
      await next.set(Pref.disconnected, true);
      await next.reset();
      final again = await open();
      expect(again.current.musicAcceptedAt, date);
      expect(again.current.musicAllowed, isFalse);
      await again.set(Pref.disconnected, false);
      await again.withdrawMusicTerms();
      final withdrawn = (await open()).current;
      expect(withdrawn.musicAcceptedAt, isNull);
      expect(withdrawn.get(Pref.disconnected), isTrue);
      expect(withdrawn.musicAllowed, isFalse);
      expect(
        (await SharedPreferences.getInstance()).getString(PreferenceStore.key),
        isNot(contains('musicTerms')),
      );
    },
  );
}
