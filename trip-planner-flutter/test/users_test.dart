import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trip_planner/core/api/api_exception.dart';
import 'package:trip_planner/core/models/user.dart';
import 'package:trip_planner/features/auth/captcha_field.dart';
import 'package:trip_planner/features/auth/captcha_logic.dart';
import 'package:trip_planner/features/profile/avatar_crop.dart';
import 'package:trip_planner/features/profile/profile_logic.dart';

const _svg = '<svg xmlns="http://www.w3.org/2000/svg" width="180" height="60" viewBox="0,0,180,60">'
    '<rect width="100%" height="100%" fill="#f0fdfa"/>'
    '<path fill="#e12d5a" d="M20.43 21.16L20.50 21.24L22.26 25.86Q26.32 26.80 32.01 22.14L37.80 21.24Z"/>'
    '<path d="M5 10 C 40 50, 90 0, 175 45" stroke="#3b82f6" fill="none"/>'
    '</svg>';

CaptchaChallenge challenge(String id, {int ttl = 300}) => CaptchaChallenge(captchaId: id, svg: _svg, expiresInSeconds: ttl);

ApiException captchaApiError({String? field, bool required = true}) => ApiException(
      400,
      'The captcha answer is wrong or expired',
      errors: [if (field != null) FieldError('captcha', field)],
      data: required ? {'captchaRequired': true} : null,
    );

void main() {
  group('captcha error helpers', () {
    test('captchaRequired flag is read from the error data', () {
      expect(captchaRequiredFrom(const ApiException(401, 'Invalid email or password', data: {'captchaRequired': true})), isTrue);
      expect(captchaRequiredFrom(const ApiException(401, 'Invalid email or password', data: {'captchaRequired': false})), isFalse);
      expect(captchaRequiredFrom(const ApiException(401, 'Invalid email or password')), isFalse);
      expect(captchaRequiredFrom(const NetworkException()), isFalse);
      expect(captchaRequiredFrom(null), isFalse);
    });

    test('captcha field errors get a clear message', () {
      expect(isCaptchaError(captchaApiError(field: 'Wrong or expired captcha')), isTrue);
      expect(isCaptchaError(const ApiException(400, 'x', errors: [FieldError('email', 'bad')])), isFalse);
      expect(captchaFieldMessage(captchaApiError(field: 'Wrong or expired captcha')), contains('new one'));
      expect(captchaFieldMessage(captchaApiError(field: 'Captcha required')), 'Type the characters of the image');
      expect(captchaFieldMessage(const ApiException(409, 'taken', errors: [FieldError('email', 'taken')])), isNull);
    });

    test('local validation needs a typed answer', () {
      expect(validateCaptchaAnswer(null), isNotNull);
      expect(validateCaptchaAnswer(const CaptchaValue('id', '  ')), isNotNull);
      expect(validateCaptchaAnswer(const CaptchaValue('id', 'ab3k9')), isNull);
    });

    test('challenge parsing', () {
      final c = CaptchaChallenge.fromJson({'captchaId': 'abc', 'svg': '<svg/>', 'expiresInSeconds': 300});
      expect(c.captchaId, 'abc');
      expect(c.expiresInSeconds, 300);
      expect(c.isValid, isTrue);
      expect(CaptchaChallenge.fromJson({}).isValid, isFalse);
    });
  });

  group('CaptchaController', () {
    test('loads a challenge and exposes the typed answer', () async {
      final c = CaptchaController(fetch: () async => challenge('c1'));
      expect(c.value, isNull);
      await c.load();
      expect(c.challenge?.captchaId, 'c1');
      expect(c.loading, isFalse);
      expect(c.value, isNull); // nothing typed yet
      c.answer.text = '  Ab3k9 ';
      expect(c.value?.captchaId, 'c1');
      expect(c.value?.captchaAnswer, 'Ab3k9');
      c.dispose();
    });

    test('reload gives a new challenge and clears the answer', () async {
      var n = 0;
      final c = CaptchaController(fetch: () async => challenge('c${++n}'));
      await c.load();
      c.answer.text = 'wrong';
      await c.reload();
      expect(c.challenge?.captchaId, 'c2');
      expect(c.answer.text, isEmpty);
      expect(c.value, isNull);
      c.dispose();
    });

    test('a failed load shows the error and keeps no challenge', () async {
      var fail = true;
      final c = CaptchaController(fetch: () async {
        if (fail) throw const NetworkException();
        return challenge('ok');
      });
      await c.load();
      expect(c.challenge, isNull);
      expect(c.loadError, 'You appear to be offline');
      expect(c.loading, isFalse);
      fail = false;
      await c.reload();
      expect(c.challenge?.captchaId, 'ok');
      expect(c.loadError, isNull);
      c.dispose();
    });

    test('an empty challenge counts as an error', () async {
      final c = CaptchaController(fetch: () async => const CaptchaChallenge(captchaId: '', svg: ''));
      await c.load();
      expect(c.challenge, isNull);
      expect(c.loadError, isNotNull);
      c.dispose();
    });

    test('an older slow load never overwrites a newer one', () async {
      final slow = Completer<CaptchaChallenge>();
      var call = 0;
      final c = CaptchaController(fetch: () {
        call++;
        return call == 1 ? slow.future : Future.value(challenge('fresh'));
      });
      final first = c.load();
      await c.reload();
      slow.complete(challenge('stale'));
      await first;
      expect(c.challenge?.captchaId, 'fresh');
      c.dispose();
    });

    testWidgets('renews the challenge shortly before it expires', (tester) async {
      var n = 0;
      final c = CaptchaController(fetch: () async => challenge('c${++n}', ttl: 60), expiryMargin: const Duration(seconds: 10));
      await c.load();
      expect(c.challenge?.captchaId, 'c1');
      await tester.pump(const Duration(seconds: 49));
      expect(c.challenge?.captchaId, 'c1');
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(c.challenge?.captchaId, 'c2');
      c.dispose();
    });
  });

  group('CaptchaField widget', () {
    testWidgets('draws the SVG, takes an answer and refreshes on tap', (tester) async {
      var n = 0;
      final c = CaptchaController(fetch: () async => challenge('c${++n}'));
      addTearDown(c.dispose);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: CaptchaField(controller: c, errorText: 'Wrong or expired captcha')))));
      await tester.pump();
      await tester.pump();
      expect(c.challenge?.captchaId, 'c1');
      expect(find.text('Security check'), findsOneWidget);
      expect(find.text('Wrong or expired captcha'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.enterText(find.byType(TextField), 'ab3k9');
      expect(c.value?.captchaAnswer, 'ab3k9');

      await tester.tap(find.byTooltip('Show another captcha'));
      await tester.pump();
      await tester.pump();
      expect(c.challenge?.captchaId, 'c2');
      expect(find.widgetWithText(TextField, 'ab3k9'), findsNothing);
    });
  });

  group('user parsing', () {
    test('login history and last connection', () {
      final u = AppUser.fromJson({
        '_id': 'u1',
        'name': 'Sam',
        'email': 's@x.io',
        'lastLoginAt': '2026-12-05T10:00:00.000Z',
        'lastLoginIp': '10.0.0.5',
        'loginHistory': [
          {'ip': '10.0.0.5', 'device': 'Chrome on Windows', 'method': 'login', 'at': '2026-12-05T10:00:00.000Z'},
          {'ip': '::1', 'device': '', 'method': 'register', 'at': '2026-12-01T08:30:00.000Z'},
          {'ip': 'bad-date', 'at': 'nope'},
        ],
      });
      expect(u.lastLoginIp, '10.0.0.5');
      expect(u.loginHistory, hasLength(3));
      expect(u.loginHistory.first.device, 'Chrome on Windows');
      expect(u.loginHistory.first.isSignUp, isFalse);
      expect(u.loginHistory[1].isSignUp, isTrue);
      expect(u.loginHistory[2].at, isNull);
      expect(u.loginHistory[2].method, 'login');
    });

    test('older payloads without history still parse', () {
      final u = AppUser.fromJson({'_id': 'u2', 'name': 'A', 'email': 'a@x.io'});
      expect(u.loginHistory, isEmpty);
      expect(u.lastLoginIp, isNull);
      expect(u.lastLoginAt, isNull);
    });

    test('avatar removal payload (avatarUrl null) clears the photo', () {
      expect(AppUser.fromJson({'_id': 'u', 'name': 'A', 'email': 'a@x.io', 'avatarUrl': '/uploads/avatars/a.webp'}).avatarUrl, '/uploads/avatars/a.webp');
      expect(AppUser.fromJson({'_id': 'u', 'name': 'A', 'email': 'a@x.io', 'avatarUrl': null}).avatarUrl, isNull);
    });

    test('connection labels', () {
      const e = LoginEvent(ip: '10.0.0.5', device: '  ', method: 'register');
      expect(connectionTypeLabel(e), 'Sign-up');
      expect(connectionTypeLabel(const LoginEvent(ip: 'x')), 'Login');
      expect(connectionDeviceLabel(e), 'Unknown');
      expect(connectionDeviceLabel(const LoginEvent(ip: 'x', device: 'Android app')), 'Android app');
      expect(connectionDateLabel(null), '-');
      expect(connectionDateLabel(DateTime.utc(2026, 12, 5, 14, 3)), '5 Dec 2026, 14:03 UTC');
      expect(lastConnectionLabel(const AppUser(id: '1', name: 'A', email: 'a@x.io')), 'Never');
      expect(lastConnectionLabel(AppUser(id: '1', name: 'A', email: 'a@x.io', lastLoginAt: DateTime.utc(2026, 12, 5), lastLoginIp: '10.0.0.5')), '10.0.0.5 - 5 Dec 2026');
      expect(lastConnectionLabel(AppUser(id: '1', name: 'A', email: 'a@x.io', lastLoginAt: DateTime.utc(2026, 12, 5))), '5 Dec 2026');
    });
  });

  group('avatar crop geometry', () {
    test('zoom 1 shows the centre square of a landscape photo', () {
      const crop = AvatarCrop(imageWidth: 400, imageHeight: 200, viewport: 100);
      expect(crop.sourceRect, const Rect.fromLTWH(100, 0, 200, 200));
    });

    test('zooming in shrinks the visible area around the centre', () {
      final crop = const AvatarCrop(imageWidth: 400, imageHeight: 200, viewport: 100).copyWith(zoom: 2);
      expect(crop.sourceRect, const Rect.fromLTWH(150, 50, 100, 100));
    });

    test('zoom is limited', () {
      const base = AvatarCrop(imageWidth: 200, imageHeight: 200, viewport: 100);
      expect(base.copyWith(zoom: 99).zoom, maxAvatarZoom);
      expect(base.copyWith(zoom: 0.1).zoom, minAvatarZoom);
    });

    test('the photo cannot be dragged out of the viewport', () {
      final crop = const AvatarCrop(imageWidth: 400, imageHeight: 200, viewport: 100).copyWith(zoom: 2, offset: const Offset(5000, -5000));
      // scale = 100/200*2 = 1: the photo is 400 x 200 px, so at most 150 px horizontally and 50 vertically
      expect(crop.offset, const Offset(150, -50));
      final r = crop.sourceRect;
      expect(r.left, 0);
      expect(r.top, 100);
      expect(r.right, lessThanOrEqualTo(400));
      expect(r.bottom, lessThanOrEqualTo(200));
    });

    test('a square photo at zoom 1 cannot move', () {
      final crop = const AvatarCrop(imageWidth: 300, imageHeight: 300, viewport: 120).copyWith(offset: const Offset(40, 40));
      expect(crop.offset, Offset.zero);
      expect(crop.sourceRect, const Rect.fromLTWH(0, 0, 300, 300));
    });

    testWidgets('renders a 256 x 256 PNG', (tester) async {
      await tester.runAsync(() async {
        final source = await decodeAvatarSource(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));
        final crop = AvatarCrop(imageWidth: source.width.toDouble(), imageHeight: source.height.toDouble(), viewport: 200);
        final png = await renderAvatar(source, crop);
        expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
        final out = await decodeAvatarSource(png);
        expect((out.width, out.height), (avatarSize, avatarSize));
        source.dispose();
        out.dispose();
      });
    });
  });
}
