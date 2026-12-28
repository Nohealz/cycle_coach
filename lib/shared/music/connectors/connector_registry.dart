import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../../services/apple_music_auth_service.dart';
import '../../settings/preferences.dart';
import 'apple_music_connector.dart';
import 'library_connection.dart';
import 'music_connector.dart';

/// Override only the platform implementation in previews and tests.
final platformMusicProvider = Provider<MusicConnector>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return AppleMusicConnector(AppleMusicAuthService(client));
});

final musicProvider = Provider<MusicConnector>((ref) {
  final connection = LibraryConnection(
    ref.watch(platformMusicProvider),
    ref.read(preferencesProvider).musicAllowed,
  );
  ref.listen(
    preferencesProvider.select((prefs) => prefs.musicAllowed),
    (_, allowed) => connection.updateAccess(allowed),
  );
  return connection;
});

/// The sole exception to the disconnected state is an explicit reconnection.
/// Settings, playback preflight, and widget rebuilds never request permission.
Future<void> connectAfterAcceptance(WidgetRef ref) async {
  final store = ref.read(preferencesProvider.notifier);
  final accepted = store.current.musicAcceptedAt;
  if (accepted == null) throw const LibraryIssue('disconnected');
  await ref.read(platformMusicProvider).authorize();
  if (store.current.musicAcceptedAt != accepted) {
    throw const LibraryIssue('disconnected');
  }
  if (store.current.get(Pref.disconnected)) {
    await store.set(Pref.disconnected, false);
  }
}
