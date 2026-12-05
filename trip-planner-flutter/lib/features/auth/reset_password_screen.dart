import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/ui/toast.dart';
import 'auth_widgets.dart';

class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key, this.token});

  /// Token of the reset link (the email link opens the web app; paste the `token=` value here).
  final String? token;

  @override
  ConsumerState<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  late final TextEditingController _token = TextEditingController(text: widget.token ?? '');
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _token.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  /// Accepts the bare token or the whole link.
  String get _cleanToken {
    final raw = _token.text.trim();
    final match = RegExp(r'token=([a-f0-9]{32,})', caseSensitive: false).firstMatch(raw);
    return match?.group(1) ?? raw;
  }

  Future<void> _submit() async {
    if (_cleanToken.length < 32) {
      setState(() => _error = 'Paste the code from the reset link');
      return;
    }
    if (_password.text.length < 8) {
      setState(() => _error = 'The password needs at least 8 characters');
      return;
    }
    if (_password.text != _confirm.text) {
      setState(() => _error = 'The two passwords differ');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(apiClientProvider).post('/auth/reset-password', body: {'token': _cleanToken, 'password': _password.text}, auth: false);
      toast('Password updated, you can now log in');
      if (mounted) context.go('/login');
    } catch (err) {
      if (mounted) setState(() => _error = err is ApiException ? err.message : errorMessage(err));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AuthScaffold(
        title: 'Choose a new password',
        subtitle: 'Paste the code from the reset email.',
        footer: TextButton(onPressed: () => context.go('/login'), child: const Text('Back to log in')),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
          TextField(controller: _token, decoration: const InputDecoration(labelText: 'Reset code or link')),
          const SizedBox(height: 12),
          PasswordField(controller: _password, label: 'New password', textInputAction: TextInputAction.next),
          const SizedBox(height: 12),
          PasswordField(controller: _confirm, label: 'Confirm password', onSubmitted: (_) => _submit()),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _loading ? null : _submit,
            child: _loading ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Update password'),
          ),
        ]),
      );
}
