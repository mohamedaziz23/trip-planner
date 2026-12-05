import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import 'auth_widgets.dart';
import 'captcha_field.dart';
import 'captcha_logic.dart';

class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _email = TextEditingController();
  bool _loading = false;
  String? _error;
  String? _done;
  String? _captchaError;
  late final CaptchaController _captcha = createCaptchaController(ref);

  @override
  void dispose() {
    _captcha.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(_email.text.trim())) {
      setState(() => _error = 'Enter a valid email');
      return;
    }
    final captcha = _captcha.value;
    final problem = validateCaptchaAnswer(captcha);
    if (problem != null) {
      setState(() {
        _error = null;
        _captchaError = problem;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _captchaError = null;
    });
    try {
      final res = await ref.read(apiClientProvider).request('POST', '/auth/forgot-password', auth: false, body: {
        'email': _email.text.trim(),
        'captchaId': captcha!.captchaId,
        'captchaAnswer': captcha.captchaAnswer,
      });
      if (mounted) setState(() => _done = res.message.isEmpty ? 'If an account exists for this email, a reset link has been sent' : res.message);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _captchaError = captchaFieldMessage(err);
        _error = authErrorMessage(err);
      });
      // each challenge is single-use: load a new one
      if (err is ApiException) unawaited(_captcha.reload());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AuthScaffold(
        title: 'Forgot your password?',
        subtitle: 'We will email you a link to choose a new one.',
        footer: TextButton(onPressed: () => context.go('/login'), child: const Text('Back to log in')),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
          if (_done != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFDCFCE7), borderRadius: BorderRadius.circular(10)),
              child: Text(_done!, style: const TextStyle(color: Color(0xFF166534))),
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: () => context.push('/reset-password'), child: const Text('I have my reset code')),
          ] else ...[
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.mail_outline, size: 20)),
            ),
            const SizedBox(height: 16),
            CaptchaField(controller: _captcha, errorText: _captchaError, onSubmitted: _submit),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _loading ? null : _submit,
              child: _loading ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Send reset link'),
            ),
          ],
        ]),
      );
}
