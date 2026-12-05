import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/util/constants.dart';
import 'auth_widgets.dart';
import 'captcha_field.dart';
import 'captcha_logic.dart';

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key, this.next, this.email});

  /// Page to open after signing up (an invitation link brings people back to `/invite/<token>`).
  final String? next;

  /// Pre-filled address (the one an invitation was sent to).
  final String? email;

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  late final TextEditingController _name = TextEditingController();
  late final TextEditingController _email = TextEditingController(text: widget.email ?? '');
  final _password = TextEditingController();
  String _currency = 'EUR';
  String _country = 'TN';
  bool _loading = false;
  String? _error;
  final Map<String, String> _fieldErrors = {};
  late final CaptchaController _captcha = createCaptchaController(ref);

  @override
  void dispose() {
    _captcha.dispose();
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  bool _validate() {
    _fieldErrors.clear();
    if (_name.text.trim().length < 2) _fieldErrors['name'] = 'Enter your name';
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(_email.text.trim())) _fieldErrors['email'] = 'Enter a valid email';
    if (_password.text.length < 8) _fieldErrors['password'] = 'At least 8 characters';
    final captchaProblem = validateCaptchaAnswer(_captcha.value);
    if (captchaProblem != null) _fieldErrors['captcha'] = captchaProblem;
    setState(() {});
    return _fieldErrors.isEmpty;
  }

  Future<void> _submit() async {
    if (!_validate()) return;
    final captcha = _captcha.value;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(authProvider.notifier).register(
            name: _name.text.trim(),
            email: _email.text.trim(),
            password: _password.text,
            baseCurrency: _currency,
            homeCountry: _country,
            captchaId: captcha?.captchaId,
            captchaAnswer: captcha?.captchaAnswer,
          );
    } catch (err) {
      if (!mounted) return;
      setState(() {
        if (err is ApiException) {
          for (final e in err.errors) {
            _fieldErrors[e.path] = e.message;
          }
        }
        final captchaMessage = captchaFieldMessage(err);
        if (captchaMessage != null) _fieldErrors['captcha'] = captchaMessage;
        _error = authErrorMessage(err);
      });
      // the challenge was consumed by this attempt, whatever the outcome: load a new one
      if (err is ApiException) unawaited(_captcha.reload());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final next = widget.next;
    return AuthScaffold(
      title: 'Create your account',
      subtitle: 'Plan trips with friends and family.',
      showServerButton: true,
      footer: Row(mainAxisSize: MainAxisSize.min, children: [
        const Text('Already registered? '),
        GestureDetector(
          onTap: () => context.go(next == null ? '/login' : '/login?next=${Uri.encodeComponent(next)}'),
          child: const Text('Log in', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF115E59))),
        ),
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(labelText: 'Name', errorText: _fieldErrors['name'], prefixIcon: const Icon(Icons.person_outline, size: 20)),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(labelText: 'Email', errorText: _fieldErrors['email'], prefixIcon: const Icon(Icons.mail_outline, size: 20)),
        ),
        const SizedBox(height: 12),
        PasswordField(controller: _password, errorText: _fieldErrors['password'], textInputAction: TextInputAction.next),
        const Padding(padding: EdgeInsets.only(top: 4, left: 4), child: Text('At least 8 characters', style: TextStyle(fontSize: 12))),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _country,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Home country', helperText: 'Used for the packing list'),
          items: [for (final c in countries) DropdownMenuItem(value: c.$1, child: Text(c.$2, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setState(() => _country = v ?? _country),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _currency,
          decoration: const InputDecoration(labelText: 'Currency'),
          items: [for (final c in currencies) DropdownMenuItem(value: c, child: Text(c))],
          onChanged: (v) => setState(() => _currency = v ?? _currency),
        ),
        const SizedBox(height: 16),
        CaptchaField(controller: _captcha, errorText: _fieldErrors['captcha'], onSubmitted: _submit),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _loading ? null : _submit,
          child: _loading ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Sign up'),
        ),
      ]),
    );
  }
}
