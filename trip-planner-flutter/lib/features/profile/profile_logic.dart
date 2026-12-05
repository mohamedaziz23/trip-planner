// Pure validators and labels of the profile screen (no Flutter widgets, easy to unit test).

import 'package:intl/intl.dart';

import '../../core/models/user.dart';

const minPasswordLength = 8;

/// The API accepts names of 2 to 80 characters (after trimming).
String? validateProfileName(String value) {
  final name = value.trim();
  if (name.length < 2) return 'Enter at least 2 characters';
  if (name.length > 80) return 'At most 80 characters';
  return null;
}

String? validateCurrentPassword(String value) => value.isEmpty ? 'Enter your current password' : null;

String? validateNewPassword(String value, {String? currentPassword}) {
  if (value.length < minPasswordLength) return 'The new password must be at least $minPasswordLength characters';
  if (currentPassword != null && currentPassword.isNotEmpty && value == currentPassword) return 'Choose a password different from the current one';
  return null;
}

String? validatePasswordConfirmation(String value, String newPassword) => value != newPassword ? 'The passwords do not match' : null;

/// A server address typed by the user: must be an http(s) URL with a host.
String? validateServerUrl(String value) {
  final text = value.trim();
  if (text.isEmpty) return 'Enter the server address';
  final uri = Uri.tryParse(text);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
    return 'Use a full address like http://192.168.1.20:4000';
  }
  return null;
}

/// Body of PATCH /users/me. A blank home country is sent as null (= not set).
Map<String, dynamic> profilePatch({required String name, required String baseCurrency, String? homeCountry}) => {
      'name': name.trim(),
      'baseCurrency': baseCurrency,
      'homeCountry': (homeCountry == null || homeCountry.isEmpty) ? null : homeCountry,
    };

/// "Login" / "Sign-up" column of the recent connections.
String connectionTypeLabel(LoginEvent e) => e.isSignUp ? 'Sign-up' : 'Login';

/// "Chrome on Windows", or "Unknown" when the API could not tell.
String connectionDeviceLabel(LoginEvent e) => e.device.trim().isEmpty ? 'Unknown' : e.device.trim();

/// Date of a connection: "5 Dec 2026, 14:03" (UTC, like the other dates of the app).
String connectionDateLabel(DateTime? at) => at == null ? '-' : '${DateFormat('d MMM y, HH:mm').format(at.toUtc())} UTC';

/// Line shown in the admin users list: "10.0.0.5 - 5 Dec 2026", or "Never" for an account that never logged in.
String lastConnectionLabel(AppUser u) {
  if (u.lastLoginAt == null) return 'Never';
  final date = DateFormat('d MMM y').format(u.lastLoginAt!.toUtc());
  final ip = u.lastLoginIp;
  return ip == null ? date : '$ip - $date';
}

/// Warning shown before logging out (unsynced writes are erased with the local data).
String logoutMessage(int pendingCount) => pendingCount > 0
    ? 'You have $pendingCount change${pendingCount == 1 ? '' : 's'} that ${pendingCount == 1 ? 'has' : 'have'} not been synced yet. '
        'Logging out will lose ${pendingCount == 1 ? 'it' : 'them'}. Log out anyway?'
    : 'You will need to log in again to use the app.';

/// "3 changes waiting to sync" / "Everything is synced".
String pendingLabel(int pendingCount) => pendingCount == 0 ? 'Everything is synced' : '$pendingCount change${pendingCount == 1 ? '' : 's'} waiting to sync';
