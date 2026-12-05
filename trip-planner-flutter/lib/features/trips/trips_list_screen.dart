import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/data/data_providers.dart';
import '../../core/models/trip.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../home/sync_indicator.dart';

/// "My trips": read from the local database, refreshed from the API when online.
class TripsListScreen extends ConsumerStatefulWidget {
  const TripsListScreen({super.key});

  @override
  ConsumerState<TripsListScreen> createState() => _TripsListScreenState();
}

class _TripsListScreenState extends ConsumerState<TripsListScreen> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh(initial: true));
  }

  Future<void> _refresh({bool initial = false}) async {
    try {
      await ref.read(syncProvider.notifier).pullTrips();
    } on NetworkException {
      // offline: the saved trips are shown
    } on ApiException catch (e) {
      if (!initial) toast(e.message, error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _joinWithCode() async {
    final controller = TextEditingController();
    final token = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Join with an invitation'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Paste the link (or the code) from the invitation email.', style: TextStyle(color: muted, fontSize: 13)),
          const SizedBox(height: 12),
          TextField(controller: controller, decoration: const InputDecoration(labelText: 'Invitation link or code')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final match = RegExp(r'[a-f0-9]{64}', caseSensitive: false).firstMatch(controller.text);
              Navigator.of(ctx).pop(match?.group(0));
            },
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (token != null && mounted) context.push('/invite/$token');
  }

  @override
  Widget build(BuildContext context) {
    final trips = ref.watch(tripsProvider);
    final online = ref.watch(onlineProvider);
    if (isWebLayout(context)) return _webBuild(trips, online);
    return Scaffold(
      appBar: AppBar(
        title: const Text('My trips'),
        actions: [
          IconButton(tooltip: 'Join with an invitation', onPressed: _joinWithCode, icon: const Icon(Icons.mail_outline)),
          const Padding(padding: EdgeInsets.only(right: 12), child: Center(child: SyncIndicator())),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => context.push('/trips/new'), icon: const Icon(Icons.add), label: const Text('New trip')),
      body: trips.when(
        loading: () => const LoadingBlock(label: 'Loading your trips…'),
        error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: _refresh),
        data: (list) {
          if (_loading && list.isEmpty) return const LoadingBlock(label: 'Loading your trips…');
          return RefreshIndicator(
            onRefresh: _refresh,
            child: list.isEmpty
                ? ListView(children: [
                    SizedBox(
                      height: MediaQuery.of(context).size.height * 0.6,
                      child: EmptyState(
                        icon: Icons.map_outlined,
                        title: 'No trips yet',
                        message: 'Create a trip, answer a few questions about it, and get an itinerary map, a shared budget and a packing list ready to go.',
                        action: FilledButton.icon(onPressed: () => context.push('/trips/new'), icon: const Icon(Icons.add), label: const Text('Plan your first trip')),
                      ),
                    ),
                  ])
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                    itemCount: list.length + (online ? 0 : 1),
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, i) {
                      if (!online && i == 0) {
                        return const Text('Offline — showing the trips saved on this device.', style: TextStyle(color: warning, fontWeight: FontWeight.w600));
                      }
                      final trip = list[online ? i : i - 1];
                      return Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: _TripCard(trip: trip)));
                    },
                  ),
          );
        },
      ),
    );
  }

  /// Browser layout (like the PWA): page header with the "New trip" button, responsive grid of cards.
  Widget _webBuild(AsyncValue<List<Trip>> trips, bool online) {
    return trips.when(
      loading: () => const LoadingBlock(label: 'Loading your trips…'),
      error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: _refresh),
      data: (list) {
        if (_loading && list.isEmpty) return const LoadingBlock(label: 'Loading your trips…');
        return SingleChildScrollView(
          child: PageContainer(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              WebPageHeader(
                title: 'My trips',
                subtitle: 'Every trip you open is saved on this device for offline use.',
                actions: [
                  OutlinedButton.icon(onPressed: _joinWithCode, icon: const Icon(Icons.mail_outline, size: 18), label: const Text('Join with an invitation')),
                  FilledButton.icon(onPressed: () => context.push('/trips/new'), icon: const Icon(Icons.add, size: 18), label: const Text('New trip')),
                ],
              ),
              if (!online)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text('Offline — showing the trips saved on this device.', style: TextStyle(color: warning, fontWeight: FontWeight.w600)),
                ),
              if (list.isEmpty)
                Card(
                  child: EmptyState(
                    icon: Icons.map_outlined,
                    title: 'No trips yet',
                    message: 'Create a trip, answer a few questions about it, and get an itinerary map, a shared budget and a packing list ready to go.',
                    action: FilledButton.icon(onPressed: () => context.push('/trips/new'), icon: const Icon(Icons.add), label: const Text('Plan your first trip')),
                  ),
                )
              else
                LayoutBuilder(builder: (context, c) {
                  final columns = c.maxWidth >= 900 ? 3 : 2;
                  const gap = 16.0;
                  final width = (c.maxWidth - gap * (columns - 1)) / columns;
                  return Wrap(spacing: gap, runSpacing: gap, children: [
                    for (final trip in list) SizedBox(width: width, child: _TripCard(trip: trip)),
                  ]);
                }),
            ]),
          ),
        );
      },
    );
  }
}

class _TripCard extends ConsumerWidget {
  const _TripCard({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = (ref.watch(pendingCountProvider(trip.id)).value ?? 0) > 0;
    final phase = trip.phase;
    final phaseColor = switch (phase) {
      'Past' => muted,
      'Ongoing' => const Color(0xFF15803D),
      _ => brand,
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/trips/${trip.id}'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            height: 120,
            width: double.infinity,
            child: Stack(fit: StackFit.expand, children: [
              Container(decoration: const BoxDecoration(gradient: LinearGradient(colors: [brand, Color(0xFF2DD4BF)], begin: Alignment.topLeft, end: Alignment.bottomRight))),
              if (trip.coverUrl != null) NetImage(trip.coverUrl, height: 120),
              Positioned(
                left: 12,
                top: 12,
                child: Row(children: [
                  TagBadge(phase, color: phaseColor, background: Colors.white),
                  if (pending) ...[const SizedBox(width: 6), const TagBadge('Not synced', color: Color(0xFF78350F), background: Color(0xFFFEF3C7))],
                ]),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(trip.title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              _line(Icons.place_outlined, '${trip.destination}, ${countryName(trip.country)}'),
              _line(Icons.calendar_today_outlined, '${formatDate(trip.startDate)} – ${formatDate(trip.endDate)} · ${trip.days} days'),
              _line(Icons.group_outlined, '${trip.members.length} participant${trip.members.length == 1 ? '' : 's'}'),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _line(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(children: [
          Icon(icon, size: 16, color: muted),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: const TextStyle(color: muted, fontSize: 13), overflow: TextOverflow.ellipsis)),
        ]),
      );
}
