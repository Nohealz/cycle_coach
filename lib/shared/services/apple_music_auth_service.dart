import 'dart:convert';
import 'package:http/http.dart' as http;

const tokenEndpoint = String.fromEnvironment('APPLE_MUSIC_TOKEN_URL');

class AppleMusicAuthService {
  final http.Client client;
  AppleMusicAuthService(this.client);
  String? _token;
  DateTime? _expiry;
  Future<String> developerToken() async {
    if (_token != null &&
        (_expiry?.isAfter(DateTime.now().add(const Duration(minutes: 5))) ??
            false)) {
      return _token!;
    }
    final url = Uri.tryParse(tokenEndpoint);
    if (url == null || url.scheme != 'https' || url.host.isEmpty) {
      throw StateError('Web Apple Music needs an HTTPS token service.');
    }
    final result = await client.post(url).timeout(const Duration(seconds: 45));
    if (result.statusCode != 200) {
      throw StateError('Apple Music service is unavailable.');
    }
    final data = jsonDecode(result.body);
    final token = data['token'] as String?;
    if (token == null || token.isEmpty) {
      throw StateError('Missing developer token.');
    }
    _expiry = DateTime.tryParse(data['expiresAt'] ?? '');
    return _token = token;
  }
}
