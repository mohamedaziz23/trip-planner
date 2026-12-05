import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show TextEditingController;

import '../../core/api/api_exception.dart';
import '../../core/util/json.dart';

/// Response of `GET /auth/captcha`.
class CaptchaChallenge {
  const CaptchaChallenge({required this.captchaId, required this.svg, this.expiresInSeconds = 300});

  final String captchaId;
  final String svg;
  final int expiresInSeconds;

  factory CaptchaChallenge.fromJson(Map<String, dynamic> j) => CaptchaChallenge(
        captchaId: str(j['captchaId']),
        svg: str(j['svg']),
        expiresInSeconds: integer(j['expiresInSeconds'], 300),
      );

  bool get isValid => captchaId.isNotEmpty && svg.isNotEmpty;
}

/// A solved (typed) challenge, ready to be sent in a request body.
class CaptchaValue {
  const CaptchaValue(this.captchaId, this.captchaAnswer);

  final String captchaId;
  final String captchaAnswer;
}

/// True when the API says a captcha must be solved (login after 3 failures, or a missing / wrong one).
/// The flag is in `data.captchaRequired` of the error envelope.
bool captchaRequiredFrom(Object? err) {
  if (err is! ApiException) return false;
  final data = err.data;
  return data is Map && data['captchaRequired'] == true;
}

/// True for the 400 the API sends when the captcha answer is missing, wrong or expired.
bool isCaptchaError(Object? err) => err is ApiException && err.fieldError('captcha') != null;

/// Text under the captcha field for a captcha error ("Wrong or expired captcha" ...), or null.
String? captchaFieldMessage(Object? err) {
  if (err is! ApiException) return null;
  final field = err.fieldError('captcha');
  if (field == null) return null;
  if (field.toLowerCase().contains('required')) return 'Type the characters of the image';
  return 'Wrong or expired captcha - a new one was loaded, try again';
}

/// Local check before sending a form that always needs a captcha.
String? validateCaptchaAnswer(CaptchaValue? value) =>
    value == null || value.captchaAnswer.trim().isEmpty ? 'Type the characters of the image' : null;

typedef CaptchaFetcher = Future<CaptchaChallenge> Function();

/// State of one captcha box: the current challenge, the typed answer, automatic renewal.
///
/// A challenge can be tried only once (the API consumes it whatever the answer), so screens call
/// [reload] after every failed attempt. The challenge is also renewed shortly before it expires.
class CaptchaController extends ChangeNotifier {
  CaptchaController({required this.fetch, this.expiryMargin = const Duration(seconds: 15)});

  final CaptchaFetcher fetch;

  /// A new challenge is loaded this long before the old one expires.
  final Duration expiryMargin;

  /// The typed answer; cleared on every new challenge.
  final TextEditingController answer = TextEditingController();

  CaptchaChallenge? challenge;
  String? loadError;
  bool loading = false;

  Timer? _expiry;
  int _requestId = 0;
  bool _disposed = false;

  /// What to put in the request body, or null while nothing is typed / no challenge is loaded.
  CaptchaValue? get value {
    final c = challenge;
    final text = answer.text.trim();
    if (c == null || text.isEmpty) return null;
    return CaptchaValue(c.captchaId, text);
  }

  /// Loads a new challenge (also used for the very first one). Older in-flight loads are ignored.
  Future<void> load() async {
    final id = ++_requestId;
    _expiry?.cancel();
    loading = true;
    loadError = null;
    notifyListeners();
    try {
      final c = await fetch();
      if (_disposed || id != _requestId) return;
      if (!c.isValid) throw const FormatException('empty captcha');
      challenge = c;
      answer.clear();
      final wait = Duration(seconds: c.expiresInSeconds) - expiryMargin;
      _expiry = Timer(wait.isNegative ? Duration.zero : wait, () => unawaited(load()));
    } catch (e) {
      if (_disposed || id != _requestId) return;
      challenge = null;
      loadError = e is FormatException ? 'Could not load the captcha' : errorMessage(e);
    } finally {
      if (!_disposed && id == _requestId) {
        loading = false;
        notifyListeners();
      }
    }
  }

  /// Alias that reads better after a failed submit or when the user taps the refresh button.
  Future<void> reload() => load();

  @override
  void dispose() {
    _disposed = true;
    _expiry?.cancel();
    answer.dispose();
    super.dispose();
  }
}
