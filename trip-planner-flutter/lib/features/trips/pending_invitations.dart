import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/api/api_exception.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';

class _Invitation {
  const _Invitation(this.id, this.email, this.expiresAt);
  final String id;
  final String email;
  final DateTime expiresAt;
}

/// Owner only: invitations emailed to people without an account, still waiting to be accepted.
/// One compact line; the full list (Resend / Cancel) opens in a dialog.
class PendingInvitations extends ConsumerStatefulWidget {
  const PendingInvitations({super.key, required this.tripId, required this.refreshKey});

  final String tripId;

  /// Change it to reload the list (after a new invitation).
  final int refreshKey;

  @override
  ConsumerState<PendingInvitations> createState() => _PendingInvitationsState();
}

class _PendingInvitationsState extends ConsumerState<PendingInvitations> {
  List<_Invitation> _items = [];
  String? _busy;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant PendingInvitations old) {
    super.didUpdateWidget(old);
    if (old.refreshKey != widget.refreshKey) unawaited(_load());
  }

  Future<void> _load() async {
    if (!ref.read(onlineProvider)) return;
    try {
      final data = await ref.read(apiClientProvider).get('/trips/${widget.tripId}/invitations');
      final list = asMapList(data).map((j) => _Invitation(str(j['_id']), str(j['email']), utcDate(j['expiresAt']))).toList();
      if (mounted) setState(() => _items = list);
    } catch (_) {
      // not critical
    }
  }

  Future<void> _cancel(_Invitation i) async {
    setState(() => _busy = i.id);
    try {
      await ref.read(apiClientProvider).delete('/trips/${widget.tripId}/invitations/${i.id}');
      toast('Invitation cancelled');
      await _load();
    } catch (err) {
      toast(errorMessage(err), error: true);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _resend(_Invitation i) async {
    setState(() => _busy = i.id);
    try {
      final res = await ref.read(apiClientProvider).request('POST', '/trips/${widget.tripId}/members', body: {'email': i.email});
      toast(res.message);
      await _load();
    } catch (err) {
      toast(err is ApiException ? err.message : errorMessage(err), error: true);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _openAll() => showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setDialog) {
            if (_items.isEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (ctx.mounted) Navigator.of(ctx).pop();
              });
            }
            final online = ref.read(onlineProvider);
            return AlertDialog(
              title: Text('Pending invitations (${_items.length})'),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Sent by email. These people join the trip once they create an account with that address.', style: TextStyle(color: muted, fontSize: 13)),
                    const SizedBox(height: 8),
                    for (final i in _items)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(i.email, overflow: TextOverflow.ellipsis),
                        subtitle: Text('Link valid until ${formatDate(i.expiresAt)}'),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                            tooltip: 'Resend',
                            onPressed: online && _busy != i.id ? () async { await _resend(i); setDialog(() {}); } : null,
                            icon: const Icon(Icons.refresh),
                          ),
                          IconButton(
                            tooltip: 'Cancel invitation',
                            onPressed: online && _busy != i.id ? () async { await _cancel(i); setDialog(() {}); } : null,
                            icon: const Icon(Icons.close),
                          ),
                        ]),
                      ),
                  ]),
                ),
              ),
              actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close'))],
            );
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    final more = _items.length - 1;
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(border: Border.all(color: line), borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        const Icon(Icons.mail_outline, size: 18, color: muted),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${_items.length} pending invitation${_items.length > 1 ? 's' : ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('${_items.first.email}${more > 0 ? ' and $more more' : ''}', style: const TextStyle(color: muted, fontSize: 12), overflow: TextOverflow.ellipsis),
          ]),
        ),
        OutlinedButton(
          onPressed: _openAll,
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
          child: Text(_items.length > 1 ? 'View all' : 'Manage'),
        ),
      ]),
    );
  }
}
