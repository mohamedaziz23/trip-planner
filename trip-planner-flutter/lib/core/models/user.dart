import '../util/json.dart';

/// One entry of `loginHistory` (most recent first, at most 10 kept by the API).
class LoginEvent {
  const LoginEvent({required this.ip, this.device = '', this.method = 'login', this.at});

  final String ip;

  /// "Chrome on Windows", "Android app"... (empty when unknown)
  final String device;

  /// `login` or `register`
  final String method;
  final DateTime? at;

  bool get isSignUp => method == 'register';

  factory LoginEvent.fromJson(Map<String, dynamic> j) => LoginEvent(
        ip: str(j['ip']),
        device: str(j['device']),
        method: str(j['method'], 'login'),
        at: dateOrNull(j['at']),
      );
}

/// The logged-in account (response of /auth/login and /users/me).
class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    this.avatarUrl,
    this.baseCurrency = 'EUR',
    this.language = 'en',
    this.homeCountry,
    this.role = 'member',
    this.isActive = true,
    this.pushEnabled = false,
    this.forumReplyNotifications = true,
    this.lastLoginAt,
    this.lastLoginIp,
    this.loginHistory = const [],
    this.createdAt,
  });

  final String id;
  final String name;
  final String email;
  final String? avatarUrl;
  final String baseCurrency;
  final String language;
  final String? homeCountry;
  final String role;
  final bool isActive;
  final bool pushEnabled;
  final bool forumReplyNotifications;
  final DateTime? lastLoginAt;

  /// IP address of the last connection (shown in the admin users list).
  final String? lastLoginIp;

  /// Recent connections, most recent first.
  final List<LoginEvent> loginHistory;
  final DateTime? createdAt;

  bool get isAdmin => role == 'admin';

  factory AppUser.fromJson(Map<String, dynamic> j) {
    final prefs = asMap(j['notificationPrefs']);
    return AppUser(
      id: str(j['_id']),
      name: str(j['name']),
      email: str(j['email']),
      avatarUrl: strOrNull(j['avatarUrl']),
      baseCurrency: str(j['baseCurrency'], 'EUR'),
      language: str(j['language'], 'en'),
      homeCountry: strOrNull(j['homeCountry']),
      role: str(j['role'], 'member'),
      isActive: boolean(j['isActive'], true),
      pushEnabled: boolean(j['pushEnabled']),
      forumReplyNotifications: boolean(prefs['forumReplies'], true),
      lastLoginAt: dateOrNull(j['lastLoginAt']),
      lastLoginIp: strOrNull(j['lastLoginIp']),
      loginHistory: asMapList(j['loginHistory']).map(LoginEvent.fromJson).toList(),
      createdAt: dateOrNull(j['createdAt']),
    );
  }
}

/// A person shown next to content (trip member, expense payer, journal author...).
class UserRef {
  const UserRef({required this.id, required this.name, this.email, this.avatarUrl});

  final String id;
  final String name;
  final String? email;
  final String? avatarUrl;

  /// The API sends either a populated object or just an id string.
  factory UserRef.fromAny(dynamic v) {
    if (v is Map) {
      final m = asMap(v);
      return UserRef(id: str(m['_id']), name: str(m['name'], '…'), email: strOrNull(m['email']), avatarUrl: strOrNull(m['avatarUrl']));
    }
    return UserRef(id: str(v), name: '…');
  }
}
