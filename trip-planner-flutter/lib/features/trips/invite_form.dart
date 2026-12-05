import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/db/local_db.dart';
import '../../core/models/trip.dart';
import '../../core/api/api_exception.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/util/json.dart';

/// "Invite by email". An existing account joins right away; an address with no account gets an
/// email with a link to sign up and join. Needs a connection.
class InviteForm extends ConsumerStatefulWidget {
  const InviteForm({super.key, required this.trip, this.onInvited});

  final Trip trip;
  final VoidCallback? onInvited;

  @override
  ConsumerState<InviteForm> createState() => _InviteFormState();
}

class _InviteFormState extends ConsumerState<InviteForm> {
  final _email = TextEditingController();
  bool _inviting = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _invite() async {
    final email = _email.text.trim();
    if (!RegExp(r'^\S+@\S+\.\S+$').hasMatch(email)) {
      setState(() => _error = 'Enter a valid email');
      return;
    }
    setState(() {
      _inviting = true;
      _error = null;
    });
    try {
      final res = await ref.read(apiClientProvider).request('POST', '/trips/${widget.trip.id}/members', body: {'email': email});
      if (res.data is Map) await LocalDb.put(Entity.trips, asMap(res.data));
      _email.clear();
      toast(res.message);
      widget.onInvited?.call();
    } catch (err) {
      if (mounted) setState(() => _error = err is ApiException ? err.message : errorMessage(err));
    } finally {
      if (mounted) setState(() => _inviting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        enabled: online,
        onSubmitted: (_) => _invite(),
        decoration: InputDecoration(
          labelText: 'Invite by email',
          hintText: 'friend@example.com',
          helperText: online ? 'No account yet? They get an email with a link to join' : 'Needs a connection',
          errorText: _error,
        ),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: online && !_inviting ? _invite : null,
        icon: _inviting ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.person_add_alt_1),
        label: const Text('Invite'),
        style: FilledButton.styleFrom(backgroundColor: brand),
      ),
    ]);
  }
}
