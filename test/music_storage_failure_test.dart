import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Use the plugin channel instead of the in-memory mock so failure also
  // exercises SharedPreferences' optimistic cache and the reload on retry.
  test(
    'failed reads, acceptance and reconnection never grant access',
    () async {
      const channel = MethodChannel('plugins.flutter.io/shared_preferences');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final persisted = <String, Object>{};
      var readError = true;
      var writeError = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'getAll') {
          if (readError) throw PlatformException(code: 'read');
          return persisted;
        }
        if (call.method == 'setString') {
          if (writeError) return false;
          persisted[call.arguments['key']] = call.arguments['value'];
          return true;
        }
        throw UnsupportedError(call.method);
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        SharedPreferences.resetStatic();
      });
      final store = PreferenceStore();
      addTearDown(store.dispose);
      await store.ready;
      expect(store.current.musicAllowed, isFalse);
      expect(store.current.get(Pref.disconnected), isTrue);
      readError = false;
      await expectLater(store.acceptMusicTerms(), throwsStateError);
      expect(store.current.musicAcceptedAt, isNull);
      expect(
        (await SharedPreferences.getInstance()).getString(PreferenceStore.key),
        isNull,
      );
      writeError = false;
      await store.acceptMusicTerms();
      expect(store.current.musicAcceptedAt, isNotNull);
      expect(store.current.musicAllowed, isFalse);
      writeError = true;
      await expectLater(store.set(Pref.disconnected, false), throwsStateError);
      expect(store.current.musicAllowed, isFalse);
      writeError = false;
      await store.set(Pref.disconnected, false);
      expect(store.current.musicAllowed, isTrue);
      await store.withdrawMusicTerms();
      expect(store.current.musicAllowed, isFalse);
    },
  );
}
