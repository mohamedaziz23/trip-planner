import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/db/local_db.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import '../auth/auth_widgets.dart';

/// Opened from the link of an invitation email: shows the trip and lets the invited person join.
class InviteScreen extends ConsumerStatefulWidget {
  const InviteScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<InviteScreen> createState() => _InviteScreenState();
}

class _InviteScreenState extends ConsumerState<InviteScreen> {
  Map<String, dynamic>? _invite;
  String? _error;
  bool _joining = false;
  String? _joinError;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data = asMap(await ref.read(apiClientProvider).get('/invitations/${widget.token}', auth: false));
      if (mounted) setState(() => _invite = data);
    } catch (err) {
      if (mounted) setState(() => _error = errorMessage(err));
    }
  }

  Future<void> _join() async {
    setState(() {
      _joining = true;
      _joinError = null;
    });
    try {
      final trip = asMap(await ref.read(apiClientProvider).post('/invitations/${widget.token}/accept'));
      await LocalDb.put(Entity.trips, trip);
      toast('You joined the trip');
      if (mounted) context.go('/trips/${str(trip['_id'])}');
    } catch (err) {
      if (mounted) {
        setState(() {
          _joinError = err is ApiException ? err.message : errorMessage(err);
          _joining = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final invite = _invite;

    Widget body;
    if (_error != null) {
      body = EmptyState(
        icon: Icons.mail_lock_outlined,
        title: 'This invitation is not available',
        message: '$_error. Ask the person who invited you to send a new one.',
        action: FilledButton(onPressed: () => context.go('/trips'), child: const Text('Go to Trip Planner')),
      );
    } else if (invite == null || auth.status == AuthStatus.loading) {
      body = const LoadingBlock(label: 'Loading invitation…');
    } else {
      final trip = asMap(invite['trip']);
      final email = str(invite['email']);
      final next = Uri.encodeComponent('/invite/${widget.token}');
      final user = auth.user;
      final sameEmail = user != null && user.email.toLowerCase() == email;

      Widget actions;
      if (auth.isAuthenticated && user != null) {
        actions = sameEmail
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_joinError != null) ...[ErrorBanner(_joinError!), const SizedBox(height: 12)],
                FilledButton(
                  onPressed: _joining ? null : _join,
                  child: _joining ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Join this trip'),
                ),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(10)),
                  child: Text('This invitation was sent to $email, but you are logged in as ${user.email}.', style: const TextStyle(color: Color(0xFF78350F))),
                ),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: () => ref.read(authProvider.notifier).logout(), child: Text('Log out and use $email')),
              ]);
      } else {
        actions = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Create an account with $email to join, or log in if you already have one.', style: const TextStyle(color: muted)),
          const SizedBox(height: 12),
          FilledButton(onPressed: () => context.go('/register?next=$next&email=${Uri.encodeComponent(email)}'), child: const Text('Create my account')),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: () => context.go('/login?next=$next'), child: const Text('I already have an account')),
        ]);
      }

      body = SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const CircleAvatar(backgroundColor: brandLight, foregroundColor: brandDark, child: Icon(Icons.mark_email_read_outlined)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('You are invited', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                        Text('${str(invite['invitedBy'])} wants to plan a trip with you.', style: const TextStyle(color: muted)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(str(trip['title']), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      const SizedBox(height: 6),
                      Row(children: [const Icon(Icons.place_outlined, size: 16, color: muted), const SizedBox(width: 6), Expanded(child: Text('${str(trip['destination'])}, ${countryName(str(trip['country']))}', style: const TextStyle(color: muted)))]),
                      const SizedBox(height: 2),
                      Row(children: [const Icon(Icons.calendar_today_outlined, size: 15, color: muted), const SizedBox(width: 6), Expanded(child: Text('${formatDate(utcDate(trip['startDate']))} – ${formatDate(utcDate(trip['endDate']))}', style: const TextStyle(color: muted)))]),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  actions,
                  const SizedBox(height: 12),
                  Text('This invitation is valid until ${formatDate(utcDate(invite['expiresAt']))}.', style: const TextStyle(color: muted, fontSize: 12)),
                ]),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(appBar: AppBar(title: const Text('Invitation')), body: SafeArea(child: body));
  }
}
