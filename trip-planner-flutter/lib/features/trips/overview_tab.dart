import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/models/trip.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/file_saver.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import '../itinerary/web_tab_body.dart';
import 'ai_plan.dart';
import 'invite_form.dart';
import 'trip_form.dart';

Future<(T?, Object?)> _settle<T>(Future<T> f) async {
  try {
    return (await f, null);
  } catch (e) {
    return (null, e);
  }
}

String tripFileName(Trip trip) => '${trip.title.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '-').toLowerCase()}-itinerary.pdf';

/// Overview of a trip: key figures, day by day, participants, preferences, PDF export.
class OverviewTab extends ConsumerStatefulWidget {
  const OverviewTab({super.key, required this.trip, this.onOpenTab});

  final Trip trip;

  /// Browser layout: switches the trip page to another tab (the mobile layout uses the TabController).
  final ValueChanged<int>? onOpenTab;

  @override
  ConsumerState<OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends ConsumerState<OverviewTab> {
  bool _exporting = false;

  /// Downloads the PDF and, at the same time, emails a copy to the logged-in user.
  Future<void> _exportPdf() async {
    final trip = widget.trip;
    setState(() => _exporting = true);
    final api = ref.read(apiClientProvider);
    final (bytes, fileError) = await _settle<Uint8List>(api.download('/trips/${trip.id}/export'));
    final (mail, mailError) = await _settle(api.request('POST', '/trips/${trip.id}/export/email'));
    final sentTo = mail == null ? null : str(asMap(mail.data)['sentTo']);
    try {
      if (bytes != null) await saveAndOpenBytes(bytes, tripFileName(trip));
      if (bytes == null) {
        toast(sentTo != null ? 'The download failed, but the PDF was sent to $sentTo' : errorMessage(fileError), error: true);
      } else if (sentTo != null) {
        toast('PDF ready and a copy was sent to $sentTo');
      } else {
        toast('PDF ready, but the email could not be sent: ${errorMessage(mailError)}', error: true);
      }
    } catch (err) {
      toast('The PDF could not be opened: ${err is ApiException ? err.message : err}', error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _openInvite() {
    final trip = widget.trip;
    final isOwner = trip.isOwner(ref.read(authProvider).user?.id);
    showFormSheet<void>(
      context,
      title: 'Invite people',
      builder: (ctx) => isOwner
          ? InviteForm(trip: trip, onInvited: () => Navigator.of(ctx).pop())
          : const Text('Only the trip owner can invite people to this trip.', style: TextStyle(color: muted)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final places = ref.watch(placesProvider(trip.id)).value ?? const [];
    final expenses = ref.watch(expensesProvider(trip.id)).value ?? const [];
    final checklist = ref.watch(checklistProvider(trip.id)).value ?? const [];
    final journal = ref.watch(journalProvider(trip.id)).value ?? const [];
    final online = ref.watch(onlineProvider);
    final tabs = DefaultTabController.maybeOf(context);
    void openItinerary() => widget.onOpenTab != null ? widget.onOpenTab!(1) : tabs?.animateTo(1);

    final spent = expenses.fold<double>(0, (s, e) => s + e.amountInBase);
    final pct = trip.budget > 0 ? (spent / trip.budget * 100).round() : 0;
    final packed = checklist.where((i) => i.isPacked).length;
    final scheduled = places.where((p) => p.day != null).length;

    Widget stat(IconData icon, String label, String value, String sub, int tab, {bool warn = false}) => Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => widget.onOpenTab != null ? widget.onOpenTab!(tab) : tabs?.animateTo(tab),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Icon(icon, size: 16, color: muted), const SizedBox(width: 6), Text(label, style: const TextStyle(color: muted, fontSize: 13))]),
                const SizedBox(height: 6),
                Text(value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800), overflow: TextOverflow.ellipsis),
                Text(sub, style: TextStyle(fontSize: 12, color: warn ? danger : muted, fontWeight: warn ? FontWeight.w600 : FontWeight.w400), overflow: TextOverflow.ellipsis),
              ]),
            ),
          ),
        );

    if (isWebLayout(context)) {
      final desktop = isDesktopLayout(context);
      final stats = [
        stat(Icons.map_outlined, 'Places', '${places.length}', '$scheduled scheduled over ${trip.days} days', 1),
        stat(Icons.account_balance_wallet_outlined, 'Spent', formatMoney(spent, trip.baseCurrency), trip.budget > 0 ? '$pct% of ${formatMoney(trip.budget, trip.baseCurrency)}' : 'No budget set', 2, warn: trip.budget > 0 && pct >= 80),
        stat(Icons.checklist, 'Packed', '$packed/${checklist.length}', 'checklist items', 3),
        stat(Icons.menu_book_outlined, 'Journal', '${journal.length}', 'entries', 4),
      ];
      final dayByDay = SectionCard(
        title: 'Day by day',
        trailing: OutlinedButton.icon(
          onPressed: _exporting || !online ? null : _exportPdf,
          icon: _exporting ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.picture_as_pdf_outlined, size: 18),
          label: const Text('Export PDF'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
        ),
        child: Column(children: [
          for (var day = 1; day <= trip.days; day++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(radius: 13, backgroundColor: dayColor(day), child: Text('$day', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(formatDate(dayDate(trip.startDate, day), pattern: 'EEEE d MMMM'), style: const TextStyle(fontWeight: FontWeight.w600)),
                    Builder(builder: (_) {
                      final names = places.where((p) => p.day == day).map((p) => p.name).toList();
                      return Text(names.isEmpty ? 'Nothing planned yet' : names.join(' → '), style: const TextStyle(color: muted, fontSize: 13), overflow: TextOverflow.ellipsis);
                    }),
                  ]),
                ),
              ]),
            ),
        ]),
      );
      final participants = SectionCard(
        title: 'Participants',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final m in trip.members)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: UserAvatar(name: m.user.name, url: m.user.avatarUrl, radius: 14),
              title: Text(m.user.name, overflow: TextOverflow.ellipsis),
              trailing: m.isOwner ? const TagBadge('Owner') : null,
            ),
          TextButton(onPressed: _openInvite, child: const Text('Invite people →')),
        ]),
      );
      final preferences = SectionCard(
        title: 'Preferences',
        child: Column(children: [
          _kv('Type', capitalize(trip.preferences.tripType)),
          _kv('Stay', capitalize(trip.preferences.accommodation)),
          _kv('Transport', capitalize(trip.preferences.transport)),
          _kv('Travellers', travellersLabel(trip.preferences)),
          if (trip.preferences.activities.isNotEmpty) _kv('Activities', trip.preferences.activities.map(capitalize).join(', ')),
          if (trip.preferences.specialNeeds.isNotEmpty) _kv('Special needs', trip.preferences.specialNeeds.map(capitalize).join(', ')),
        ]),
      );
      return WebTabBody(children: [
        LayoutBuilder(builder: (context, c) {
          const gap = 12.0;
          final columns = desktop ? 4 : 2;
          final width = (c.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(spacing: gap, runSpacing: gap, children: [for (final s in stats) SizedBox(width: width, height: 108, child: s)]);
        }),
        const SizedBox(height: 24),
        AiPlanCard(trip: trip, onApplied: openItinerary),
        const SizedBox(height: 24),
        if (desktop)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 2, child: dayByDay),
            const SizedBox(width: 24),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [participants, const SizedBox(height: 24), preferences])),
          ])
        else ...[
          dayByDay,
          const SizedBox(height: 24),
          participants,
          const SizedBox(height: 24),
          preferences,
        ],
      ]);
    }

    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _Hero(trip: trip),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 2.2,
              children: [
                stat(Icons.map_outlined, 'Places', '${places.length}', '$scheduled scheduled over ${trip.days} days', 1),
                stat(Icons.account_balance_wallet_outlined, 'Spent', formatMoney(spent, trip.baseCurrency), trip.budget > 0 ? '$pct% of ${formatMoney(trip.budget, trip.baseCurrency)}' : 'No budget set', 2, warn: trip.budget > 0 && pct >= 80),
                stat(Icons.checklist, 'Packed', '$packed/${checklist.length}', 'checklist items', 3),
                stat(Icons.menu_book_outlined, 'Journal', '${journal.length}', 'entries', 4),
              ],
            ),
            const SizedBox(height: 12),
            AiPlanCard(trip: trip, onApplied: openItinerary),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Day by day',
              trailing: OutlinedButton.icon(
                onPressed: _exporting || !online ? null : _exportPdf,
                icon: _exporting ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.picture_as_pdf_outlined, size: 18),
                label: const Text('Export PDF'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
              ),
              child: Column(children: [
                for (var day = 1; day <= trip.days; day++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      CircleAvatar(radius: 13, backgroundColor: dayColor(day), child: Text('$day', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(formatDate(dayDate(trip.startDate, day), pattern: 'EEEE d MMMM'), style: const TextStyle(fontWeight: FontWeight.w600)),
                          Builder(builder: (_) {
                            final names = places.where((p) => p.day == day).map((p) => p.name).toList();
                            return Text(names.isEmpty ? 'Nothing planned yet' : names.join(' → '), style: const TextStyle(color: muted, fontSize: 13));
                          }),
                        ]),
                      ),
                    ]),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Participants',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final m in trip.members)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: UserAvatar(name: m.user.name, url: m.user.avatarUrl, radius: 16),
                    title: Text(m.user.name, overflow: TextOverflow.ellipsis),
                    trailing: m.isOwner ? const TagBadge('Owner') : null,
                  ),
                TextButton.icon(onPressed: _openInvite, icon: const Icon(Icons.person_add_alt_1, size: 18), label: const Text('Invite people')),
              ]),
            ),
            const SizedBox(height: 12),
            SectionCard(
              title: 'Preferences',
              child: Column(children: [
                _kv('Type', capitalize(trip.preferences.tripType)),
                _kv('Stay', capitalize(trip.preferences.accommodation)),
                _kv('Transport', capitalize(trip.preferences.transport)),
                _kv('Travellers', travellersLabel(trip.preferences)),
                if (trip.preferences.activities.isNotEmpty) _kv('Activities', trip.preferences.activities.map(capitalize).join(', ')),
                if (trip.preferences.specialNeeds.isNotEmpty) _kv('Special needs', trip.preferences.specialNeeds.map(capitalize).join(', ')),
              ]),
            ),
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

class _Hero extends StatelessWidget {
  const _Hero({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(children: [
          Container(
            height: 150,
            width: double.infinity,
            decoration: const BoxDecoration(gradient: LinearGradient(colors: [brand, brandDark], begin: Alignment.topLeft, end: Alignment.bottomRight)),
          ),
          if (trip.coverUrl != null) Positioned.fill(child: Opacity(opacity: 0.35, child: NetImage(trip.coverUrl, height: 150))),
          Positioned(
            left: 16,
            right: 16,
            bottom: 14,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(trip.title, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Row(children: [
                const Icon(Icons.place_outlined, size: 16, color: Colors.white70),
                const SizedBox(width: 4),
                Flexible(child: Text('${trip.destination}, ${countryName(trip.country)}', style: const TextStyle(color: Colors.white), overflow: TextOverflow.ellipsis)),
              ]),
              const SizedBox(height: 2),
              Row(children: [
                const Icon(Icons.calendar_today_outlined, size: 14, color: Colors.white70),
                const SizedBox(width: 4),
                Flexible(child: Text('${formatDate(trip.startDate)} – ${formatDate(trip.endDate)} (${trip.days} days)', style: const TextStyle(color: Colors.white), overflow: TextOverflow.ellipsis)),
              ]),
            ]),
          ),
        ]),
      );
}
