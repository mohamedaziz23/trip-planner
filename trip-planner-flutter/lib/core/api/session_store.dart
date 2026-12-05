import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Holds the session tokens.
///
/// - access token: memory only (15 minutes)
/// - refresh token: platform secure storage (Keychain / Keystore), rotated on every use
class SessionStore {
  SessionStore() : _storage = const FlutterSecureStorage();

  static const _refreshKey = 'tp_refresh_token';
  final FlutterSecureStorage _storage;

  String? accessToken;

  Future<String?> readRefreshToken() async {
    try {
      return await _storage.read(key: _refreshKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveRefreshToken(String? token) async {
    try {
      if (token == null) {
        await _storage.delete(key: _refreshKey);
      } else {
        await _storage.write(key: _refreshKey, value: token);
      }
    } catch (_) {
      // secure storage unavailable: the user will simply have to log in again next time
    }
  }

  Future<void> clear() async {
    accessToken = null;
    await saveRefreshToken(null);
  }
}
