import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where the Express API lives.
///
/// Default: `http://10.0.2.2:4000` on the Android emulator (the host machine),
/// `http://localhost:4000` elsewhere. Override at build time with
/// `--dart-define=API_URL=http://192.168.1.20:4000`, or at run time from the login
/// screen ("Server" button) - useful on a real phone.
class AppConfig {
  AppConfig._();

  static const _prefsKey = 'api_base_url';
  static const _defined = String.fromEnvironment('API_URL');
  static String _baseUrl = _fallback();

  /// Origin of the API without trailing slash and without `/api/v1`.
  static String get baseUrl => _baseUrl;

  /// Base URL of every REST call.
  static String get apiUrl => '$_baseUrl/api/v1';

  /// Where the web app (PWA) of the same deployment lives: public share links point to it.
  /// In development the API is on :4000 and the web app on :3000.
  static String get webUrl => _baseUrl.endsWith(':4000') ? '${_baseUrl.substring(0, _baseUrl.length - 5)}:3000' : _baseUrl;

  static String _fallback() {
    if (_defined.isNotEmpty) return _defined;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) return 'http://10.0.2.2:4000';
    return 'http://localhost:4000';
  }

  /// Reads the URL saved by the user, if any. Call once at startup.
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefsKey);
    if (saved != null && saved.isNotEmpty) _baseUrl = saved;
  }

  static Future<void> setBaseUrl(String url) async {
    var clean = url.trim();
    while (clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    if (clean.endsWith('/api/v1')) clean = clean.substring(0, clean.length - 7);
    if (clean.isEmpty) return;
    _baseUrl = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, clean);
  }

  static Future<void> resetBaseUrl() async {
    _baseUrl = _fallback();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
  }

  /// Uploaded images come back as `/uploads/x.jpg` (local storage) or as full
  /// Cloudinary URLs. Returns something `Image.network` can load.
  static String resolveUrl(String? url, {int? width}) {
    if (url == null || url.isEmpty) return '';
    if (url.startsWith('http')) {
      if (width != null && url.contains('res.cloudinary.com') && url.contains('/upload/')) {
        return url.replaceFirst('/upload/', '/upload/f_auto,q_auto,w_$width,c_limit/');
      }
      return url;
    }
    return '$_baseUrl$url';
  }
}
