import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/data/data_providers.dart';
import '../../core/models/trip.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../budget/budget_tab.dart';
import '../discover/discover_tab.dart';
import '../checklist/checklist_tab.dart';
import '../home/sync_indicator.dart';
import '../itinerary/itinerary_tab.dart';
import '../journal/journal_tab.dart';
import 'ai_plan.dart';
import 'overview_tab.dart';
import 'settings_tab.dart';

/// One trip with its seven tabs: Overview, Itinerary, Explore, Budget, Checklist, Journal, Settings.
class TripScreen extends ConsumerWidget {
  const TripScreen({super.key, required this.tripId, this.initialTab = 0, this.offerPlan = false});

  final String tripId;
  final int initialTab;

  /// Right after the trip was created: offer the AI plan in a pop-up.
  final bool offerPlan;

  static const _tabs = ['Overview', 'Itinerary', 'Explore', 'Budget', 'Checklist', 'Journal', 'Settings'];

  void _back(BuildContext context) => context.canPop() ? context.pop() : context.go('/trips');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(tripProvider(tripId)).value;
    final load = ref.watch(tripLoadProvider(tripId)).value ?? TripLoadState.loading;

    if (trip == null) {
      final Widget body;
      if (load == TripLoadState.offline) {
        body = EmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'This trip is not available offline',
          message: 'It has not been opened on this device yet. Reconnect to download it.',
          action: FilledButton(onPressed: () => _back(context), child: const Text('Back to my trips')),
        );
      } else if (load == TripLoadState.notFound) {
        body = EmptyState(
          icon: Icons.search_off,
          title: 'Trip not found',
          message: 'It may have been deleted, or you are no longer a participant.',
          action: FilledButton(onPressed: () => _back(context), child: const Text('Back to my trips')),
        );
      } else if (load == TripLoadState.error) {
        body = ErrorBlock(message: 'The trip could not be loaded.', onRetry: () => ref.invalidate(tripLoadProvider(tripId)));
      } else {
        body = const LoadingBlock(label: 'Loading trip…');
      }
      if (isWebLayout(context)) return Center(child: SingleChildScrollView(child: PageContainer(maxWidth: 720, child: Card(child: body))));
      return Scaffold(appBar: AppBar(leading: BackButton(onPressed: () => _back(context))), body: body);
    }

    if (isWebLayout(context)) return _WebTripPage(trip: trip, load: load, initialTab: initialTab, offerPlan: offerPlan);

    return DefaultTabController(
      length: _tabs.length,
      initialIndex: initialTab.clamp(0, _tabs.length - 1),
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: () => _back(context)),
          title: Text(trip.title, overflow: TextOverflow.ellipsis),
          actions: const [Padding(padding: EdgeInsets.only(right: 12), child: Center(child: SyncIndicator()))],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: brand,
            indicatorColor: brand,
            tabs: [for (final t in _tabs) Tab(text: t)],
          ),
        ),
        body: Column(children: [
          if (load == TripLoadState.offline)
            Container(
              width: double.infinity,
              color: const Color(0xFFFEF3C7),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: const Text('Offline copy — changes you make are saved on this device and synced later.', style: TextStyle(fontSize: 12, color: Color(0xFF78350F), fontWeight: FontWeight.w600)),
            ),
          Builder(builder: (ctx) => PlanOffer(trip: trip, offer: offerPlan, onApplied: () => DefaultTabController.of(ctx).animateTo(1))),
          Expanded(
            child: TabBarView(children: [
              OverviewTab(trip: trip),
              ItineraryTab(trip: trip),
              DiscoverTab(trip: trip),
              BudgetTab(trip: trip),
              ChecklistTab(trip: trip),
              JournalTab(trip: trip),
              SettingsTab(trip: trip),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Browser layout (like the PWA trip layout): a gradient header with the title, place, dates and the
/// tab strip, then the active tab in the same centered column. Tab state is kept (IndexedStack).
class _WebTripPage extends StatefulWidget {
  const _WebTripPage({required this.trip, required this.load, required this.initialTab, required this.offerPlan});

  final Trip trip;
  final TripLoadState load;
  final int initialTab;

  /// Right after the trip was created: offer the AI plan in a pop-up.
  final bool offerPlan;

  @override
  State<_WebTripPage> createState() => _WebTripPageState();
}

class _WebTripPageState extends State<_WebTripPage> {
  late int _tab = widget.initialTab.clamp(0, TripScreen._tabs.length - 1);

  @override
  void didUpdateWidget(_WebTripPage old) {
    super.didUpdateWidget(old);
    if (old.initialTab != widget.initialTab) _tab = widget.initialTab.clamp(0, TripScreen._tabs.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final tabs = TripScreen._tabs;
    return PageContainer(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(children: [
            Positioned.fill(child: Container(decoration: const BoxDecoration(gradient: LinearGradient(colors: [brand, brandDark], begin: Alignment.topLeft, end: Alignment.bottomRight)))),
            if (trip.coverUrl != null) Positioned.fill(child: Opacity(opacity: 0.3, child: NetImage(trip.coverUrl, height: 160))),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(trip.title, style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Wrap(spacing: 20, runSpacing: 4, children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.place_outlined, size: 16, color: Color(0xFFF0FDFA)),
                    const SizedBox(width: 6),
                    Text('${trip.destination}, ${countryName(trip.country)}', style: const TextStyle(color: Color(0xFFF0FDFA), fontSize: 14)),
                  ]),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.calendar_today_outlined, size: 15, color: Color(0xFFF0FDFA)),
                    const SizedBox(width: 6),
                    Text('${formatDate(trip.startDate)} – ${formatDate(trip.endDate)} (${trip.days} days)', style: const TextStyle(color: Color(0xFFF0FDFA), fontSize: 14)),
                  ]),
                ]),
                const SizedBox(height: 20),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(children: [
                    for (var i = 0; i < tabs.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Material(
                          color: i == _tab ? canvas : Colors.transparent,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                          child: InkWell(
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                            hoverColor: Colors.white12,
                            onTap: () => setState(() => _tab = i),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              child: Text(tabs[i], style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: i == _tab ? ink : const Color(0xFFF0FDFA))),
                            ),
                          ),
                        ),
                      ),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
        if (widget.load == TripLoadState.offline)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(10)),
            child: const Text('Offline copy — changes you make are saved on this device and synced later.', style: TextStyle(fontSize: 13, color: Color(0xFF78350F), fontWeight: FontWeight.w600)),
          ),
        PlanOffer(trip: trip, offer: widget.offerPlan, onApplied: () => setState(() => _tab = 1)),
        Expanded(
          child: IndexedStack(index: _tab, children: [
            _TabHost(active: _tab == 0, child: OverviewTab(trip: trip, onOpenTab: (i) => setState(() => _tab = i))),
            _TabHost(active: _tab == 1, child: ItineraryTab(trip: trip)),
            _TabHost(active: _tab == 2, child: DiscoverTab(trip: trip)),
            _TabHost(active: _tab == 3, child: BudgetTab(trip: trip)),
            _TabHost(active: _tab == 4, child: ChecklistTab(trip: trip)),
            _TabHost(active: _tab == 5, child: JournalTab(trip: trip)),
            _TabHost(active: _tab == 6, child: SettingsTab(trip: trip)),
          ]),
        ),
      ]),
    );
  }
}

/// Keeps an inactive tab out of hit-testing and semantics (IndexedStack already hides it visually).
class _TabHost extends StatelessWidget {
  const _TabHost({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeFocus(excluding: !active, child: child);
}
