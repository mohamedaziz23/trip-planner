import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import 'auth_widgets.dart';
import 'captcha_field.dart';
import 'captcha_logic.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.next});

  /// Page to open after logging in (set by the router redirect or an invitation link).
  final String? next;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  String? _error;

  // shown only after the API asked for it (3 failed attempts for this email)
  late final CaptchaController _captcha = createCaptchaController(ref);
  bool _captchaRequired = false;
  String? _captchaError;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _captcha.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Enter your email and password');
      return;
    }
    CaptchaValue? captcha;
    if (_captchaRequired) {
      captcha = _captcha.value;
      final problem = validateCaptchaAnswer(captcha);
      if (problem != null) {
        setState(() => _captchaError = problem);
        return;
      }
    }
    setState(() {
      _loading = true;
      _error = null;
      _captchaError = null;
    });
    try {
      // the router redirect opens `next` (or the trip list) once the session exists
      await ref.read(authProvider.notifier).login(
            _email.text.trim(),
            _password.text,
            captchaId: captcha?.captchaId,
            captchaAnswer: captcha?.captchaAnswer,
          );
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = authErrorMessage(err);
        if (captchaRequiredFrom(err)) {
          _captchaRequired = true;
          _captchaError = isCaptchaError(err) ? captchaFieldMessage(err) : null;
        }
      });
      // a challenge can be tried once: show a fresh one after every failed attempt
      // (when the box has just appeared it loads its first challenge by itself)
      if (captcha != null && err is ApiException) unawaited(_captcha.reload());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final next = widget.next;
    return AuthScaffold(
      title: 'Welcome back',
      subtitle: 'Log in to pick up your trips where you left them.',
      showServerButton: true,
      footer: Row(mainAxisSize: MainAxisSize.min, children: [
        const Text('No account yet? '),
        GestureDetector(
          onTap: () => context.go(next == null ? '/register' : '/register?next=${Uri.encodeComponent(next)}'),
          child: const Text('Sign up', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF115E59))),
        ),
      ]),
      child: AutofillGroup(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline, size: 20)),
          ),
          const SizedBox(height: 12),
          PasswordField(
            controller: _password,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
          ),
          if (_captchaRequired) ...[
            const SizedBox(height: 16),
            CaptchaField(controller: _captcha, errorText: _captchaError, onSubmitted: _submit),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: () => context.push('/forgot-password'), child: const Text('Forgot password?')),
          ),
          const SizedBox(height: 4),
          FilledButton(
            onPressed: _loading ? null : _submit,
            child: _loading ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Log in'),
          ),
        ]),
      ),
    );
  }
}
