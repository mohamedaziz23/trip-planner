import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/db/local_db.dart';
import '../../core/models/trip.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import 'invite_form.dart';
import 'pending_invitations.dart';
import 'share_link_card.dart';
import 'trip_form.dart';
import 'trip_form_values.dart';

/// Settings of a trip: details, cover, participants and invitations, public link, deletion.
class SettingsTab extends ConsumerStatefulWidget {
  const SettingsTab({super.key, required this.trip});

  final Trip trip;

  @override
  ConsumerState<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends ConsumerState<SettingsTab> {
  int _invitesKey = 0;
  bool _coverBusy = false;

  Trip get trip => widget.trip;

  Future<void> _saveDetails(TripFormValues values) async {
    final online = ref.read(onlineProvider);
    final sync = ref.read(syncProvider.notifier);
    await sync.updateDoc(Entity.trips, trip.id, trip.id, values.toPayload());
    toast(online ? 'Trip saved — the checklist was updated for the new preferences' : 'Saved on this device — will sync later');
    if (online) {
      unawaited(Future<void>.delayed(const Duration(milliseconds: 800), () async {
        try {
          await sync.pullTrip(trip.id);
        } catch (_) {
          // the local copy stays valid
        }
      }));
    }
  }

  void _editDetails() => showFormSheet<void>(
        context,
        title: 'Trip details',
        builder: (ctx) => TripForm(
          initial: TripFormValues.fromTrip(trip),
          submitLabel: 'Save changes',
          onSubmit: (values) async {
            await _saveDetails(values);
            if (ctx.mounted) Navigator.of(ctx).pop();
          },
        ),
      );

  Future<void> _uploadCover() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2000, imageQuality: 85);
    if (file == null) return;
    setState(() => _coverBusy = true);
    try {
      final data = await ref.read(apiClientProvider).post('/trips/${trip.id}/cover', form: await ApiClient.imageForm('cover', [file]));
      if (data is Map) await LocalDb.put(Entity.trips, asMap(data));
      toast('Cover updated');
    } catch (err) {
      toast(errorMessage(err), error: true);
    } finally {
      if (mounted) setState(() => _coverBusy = false);
    }
  }

  Future<void> _removeMember(TripMember m, {required bool self}) async {
    final ok = await confirmDialog(
      context,
      title: self ? 'Leave this trip?' : 'Remove ${m.user.name}?',
      message: self ? 'You will lose access to it.' : '${m.user.name} will no longer see this trip.',
      confirmLabel: self ? 'Leave' : 'Remove',
      destructive: true,
    );
    if (!ok) return;
    try {
      final data = await ref.read(apiClientProvider).delete('/trips/${trip.id}/members/${m.user.id}');
      if (self) {
        await LocalDb.removeTripLocally(trip.id);
        if (mounted) context.go('/trips');
      } else if (data is Map) {
        await LocalDb.put(Entity.trips, asMap(data));
      }
    } catch (err) {
      toast(errorMessage(err), error: true);
    }
  }

  Future<void> _deleteTrip() async {
    final ok = await confirmDialog(
      context,
      title: 'Delete "${trip.title}"?',
      message: 'This deletes the trip with all its places, expenses, checklist and journal for every participant. It cannot be undone.',
      confirmLabel: 'Delete trip',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(syncProvider.notifier).deleteDoc(Entity.trips, trip.id, trip.id);
    toast('Trip deleted');
    if (mounted) context.go('/trips');
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final online = ref.watch(onlineProvider);
    final isOwner = trip.isOwner(user?.id);

    final web = isWebLayout(context);
    return ListView(padding: EdgeInsets.fromLTRB(web ? 0 : 16, web ? 16 : 12, web ? 0 : 16, 32), children: [
      Center(
        child: ConstrainedBox(
          // like the PWA settings page: a single `max-w-3xl` column
          constraints: BoxConstraints(maxWidth: web ? 768 : 720),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionCard(
              title: 'Trip details',
              subtitle: 'The essentials. Open the full form to change dates, budget and preferences.',
              trailing: OutlinedButton.icon(
                onPressed: _editDetails,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('See more & edit'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
              ),
              child: Column(children: [
                _kv('Destination', '${trip.destination}, ${countryName(trip.country)}'),
                _kv('Dates', '${formatDate(trip.startDate)} – ${formatDate(trip.endDate)} · ${trip.days} days'),
                _kv('Budget', trip.budget > 0 ? formatMoney(trip.budget, trip.baseCurrency) : 'No budget set'),
                _kv('Currency', trip.baseCurrency),
              ]),
            ),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Cover image',
              subtitle: 'Shown on your trip list and header.',
              child: Row(children: [
                if (trip.coverUrl != null) ...[NetImage(trip.coverUrl, width: 72, height: 48, radius: 8), const SizedBox(width: 12)],
                OutlinedButton.icon(
                  onPressed: online && !_coverBusy ? _uploadCover : null,
                  icon: _coverBusy ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(online ? 'Upload an image' : 'Needs a connection'),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Participants',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final m in trip.members)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: UserAvatar(name: m.user.name, url: m.user.avatarUrl),
                    title: Text(m.user.name, overflow: TextOverflow.ellipsis),
                    subtitle: Text(m.user.email ?? '', overflow: TextOverflow.ellipsis),
                    trailing: m.isOwner
                        ? const TagBadge('Owner')
                        : ((isOwner || m.user.id == user?.id)
                            ? TextButton.icon(
                                onPressed: online ? () => _removeMember(m, self: m.user.id == user?.id) : null,
                                icon: Icon(m.user.id == user?.id ? Icons.logout : Icons.close, size: 18),
                                label: Text(m.user.id == user?.id ? 'Leave' : 'Remove'),
                              )
                            : null),
                  ),
                if (isOwner) ...[
                  const SizedBox(height: 12),
                  InviteForm(trip: trip, onInvited: () => setState(() => _invitesKey++)),
                  PendingInvitations(tripId: trip.id, refreshKey: _invitesKey),
                ],
              ]),
            ),
            if (isOwner) ...[
              const SizedBox(height: 12),
              ShareLinkCard(trip: trip),
              const SizedBox(height: 12),
              Card(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFFECACA))),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Delete trip', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: const Color(0xFF991B1B))),
                    const SizedBox(height: 4),
                    const Text('Deletes the trip and all of its places, expenses, checklist items and journal entries for every participant.', style: TextStyle(color: muted, fontSize: 13)),
                    if (!online) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Offline: the deletion will be applied when you reconnect.', style: TextStyle(color: warning, fontSize: 12))),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _deleteTrip,
                      style: FilledButton.styleFrom(backgroundColor: danger),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Delete this trip'),
                    ),
                  ]),
                ),
              ),
            ],
          ]),
        ),
      ),
    ]);
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 100, child: Text(k, style: const TextStyle(color: muted))),
          Expanded(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );
}
