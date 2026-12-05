import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_client.dart';
import '../api/api_exception.dart';
import '../api/session_store.dart';
import '../db/local_db.dart';
import '../models/user.dart';
import '../util/json.dart';

final sessionStoreProvider = Provider<SessionStore>((ref) => SessionStore());

/// The single HTTP client of the app.
final apiClientProvider = Provider<ApiClient>((ref) => ApiClient(ref.watch(sessionStoreProvider)));

enum AuthStatus { loading, authenticated, anonymous }

class AuthState {
  const AuthState(this.status, {this.user, this.offlineSession = false});

  final AuthStatus status;
  final AppUser? user;

  /// true when we trust the cached user because the API is unreachable.
  final bool offlineSession;

  bool get isAuthenticated => status == AuthStatus.authenticated && user != null;
}

final authProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

/// Session of the logged-in user (login, register, logout, restore at startup).
///
/// Counterpart of `trip-planner-web/src/lib/auth.tsx`.
class AuthController extends Notifier<AuthState> {
  static const _userKey = 'user';

  ApiClient get _api => ref.read(apiClientProvider);

  @override
  AuthState build() {
    final sub = _api.sessionChanges.listen(_onSessionChange);
    ref.onDispose(sub.cancel);
    Future.microtask(_restore);
    return const AuthState(AuthStatus.loading);
  }

  AppUser? _cachedUser() {
    final raw = LocalDb.getMeta(_userKey);
    return raw is Map ? AppUser.fromJson(asMap(raw)) : null;
  }

  Future<void> _restore() async {
    final cached = _cachedUser();
    try {
      final token = await _api.refreshSession();
      if (token == null && state.status == AuthStatus.loading) state = const AuthState(AuthStatus.anonymous);
    } on NetworkException {
      // API unreachable: keep working offline with the last known user
      if (cached != null && await _api.hasRefreshToken) {
        state = AuthState(AuthStatus.authenticated, user: cached, offlineSession: true);
      } else {
        state = const AuthState(AuthStatus.anonymous);
      }
    }
  }

  void _onSessionChange(Map<String, dynamic>? userJson) {
    if (userJson == null) {
      final hadUser = _cachedUser() != null;
      state = const AuthState(AuthStatus.anonymous);
      if (hadUser) unawaited(LocalDb.clearAll());
      return;
    }
    unawaited(LocalDb.setMeta(_userKey, userJson));
    state = AuthState(AuthStatus.authenticated, user: AppUser.fromJson(userJson));
  }

  Future<AppUser> _start(Map<String, dynamic> data) async {
    final userJson = asMap(data['user']);
    final user = AppUser.fromJson(userJson);
    final previous = _cachedUser();
    if (previous != null && previous.id != user.id) await LocalDb.clearAll();
    await _api.startSession(accessToken: str(data['accessToken']), refreshToken: strOrNull(data['refreshToken']));
    await LocalDb.setMeta(_userKey, userJson);
    state = AuthState(AuthStatus.authenticated, user: user);
    return user;
  }

  /// [captchaId] / [captchaAnswer]: only needed after the API asked for a captcha (`captchaRequired`).
  Future<AppUser> login(String email, String password, {String? captchaId, String? captchaAnswer}) async =>
      _start(asMap(await _api.post('/auth/login', auth: false, body: {
        'email': email,
        'password': password,
        'captchaId': ?captchaId,
        'captchaAnswer': ?captchaAnswer,
      })));

  /// Sign-up always needs a solved captcha ([captchaId] + [captchaAnswer]).
  Future<AppUser> register({
    required String name,
    required String email,
    required String password,
    String? baseCurrency,
    String? homeCountry,
    String? captchaId,
    String? captchaAnswer,
  }) async =>
      _start(asMap(await _api.post('/auth/register', auth: false, body: {
        'name': name,
        'email': email,
        'password': password,
        'baseCurrency': ?baseCurrency,
        'homeCountry': ?homeCountry,
        'captchaId': ?captchaId,
        'captchaAnswer': ?captchaAnswer,
      })));

  Future<void> logout() async {
    await _api.logoutRemote();
    await _api.endSession();
    await LocalDb.clearAll();
    state = const AuthState(AuthStatus.anonymous);
  }

  /// Stores an updated profile (after PATCH /users/me, avatar upload...).
  Future<void> setUser(Map<String, dynamic> userJson) async {
    await LocalDb.setMeta(_userKey, userJson);
    state = AuthState(AuthStatus.authenticated, user: AppUser.fromJson(userJson), offlineSession: state.offlineSession);
  }

  /// Reloads GET /users/me.
  Future<void> refreshProfile() async => setUser(asMap(await _api.get('/users/me')));
}
