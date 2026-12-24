import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'apple_music_connector.dart';
import 'music_connector.dart';
import '../../services/apple_music_auth_service.dart';

final musicProvider = Provider<MusicConnector>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return AppleMusicConnector(AppleMusicAuthService(client));
});
