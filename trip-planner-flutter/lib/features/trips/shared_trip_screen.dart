import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/api/api_exception.dart';
import '../../core/models/trip_docs.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/file_saver.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import 'share_link.dart';

/// Read-only itinerary opened from a public share link (no account needed).
class SharedTripScreen extends ConsumerStatefulWidget {
  const SharedTripScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<SharedTripScreen> createState() => _SharedTripScreenState();
}

class _SharedTripScreenState extends ConsumerState<SharedTripScreen> {
  Map<String, dynamic>? _trip;
  List<Place> _places = [];
  String? _error;
  bool _pdfBusy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data = asMap(await ref.read(apiClientProvider).get('/share/${widget.token}', auth: false));
      if (!mounted) return;
      setState(() {
        _trip = asMap(data['trip']);
        _places = asMapList(data['places']).map((j) => Place.fromJson({...j, 'trip': ''})).toList();
      });
    } catch (err) {
      if (mounted) setState(() => _error = err is ApiException ? err.message : errorMessage(err));
    }
  }

  /// Public read-only PDF (no account; the budget and costs are not in it).
  Future<void> _downloadPdf() async {
    setState(() => _pdfBusy = true);
    try {
      await saveAndOpenBytes(await fetchSharedPdf(widget.token), sharedPdfFileName(str(_trip?['title'])));
    } catch (err) {
      toast(errorMessage(err), error: true);
    } finally {
      if (mounted) setState(() => _pdfBusy = false);
    }
  }

  Widget _pdfButton({required bool onBrand}) => FilledButton.icon(
        onPressed: _pdfBusy ? null : _downloadPdf,
        icon: _pdfBusy ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.picture_as_pdf_outlined, size: 18),
        label: const Text('Download PDF'),
        style: onBrand ? FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: brandDark, disabledBackgroundColor: Colors.white70) : null,
      );

  @override
  Widget build(BuildContext context) {
    final web = isWebLayout(context);
    final desktop = isDesktopLayout(context);
    final trip = _trip;
    Widget body;
    if (_error != null) {
      body = EmptyState(icon: Icons.link_off, title: 'This link is not available', message: _error, action: FilledButton(onPressed: () => context.go('/trips'), child: const Text('Discover Trip Planner')));
    } else if (trip == null) {
      body = const LoadingBlock(label: 'Loading itinerary…');
    } else {
      final start = utcDate(trip['startDate']);
      final end = utcDate(trip['endDate']);
      final days = tripDays(start, end);
      final members = asMapList(trip['members']).map((m) => str(m['name'])).where((n) => n.isNotEmpty).toList();
      final unscheduled = _places.where((p) => p.day == null).toList();
      final dayCards = [for (var day = 1; day <= days; day++) _DayCard(day: day, date: dayDate(start, day), places: _places.where((p) => p.day == day).toList())];
      final notScheduled = unscheduled.isEmpty
          ? null
          : SectionCard(title: 'Not scheduled yet', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final p in unscheduled) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('• ${p.name}'))]));

      if (web) {
        // like the PWA page: banner with the download button, then the days in a two-column grid
        final coverUrl = strOrNull(trip['coverUrl']);
        body = ListView(children: [
          PageContainer(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Stack(children: [
                  Positioned.fill(child: Container(decoration: const BoxDecoration(gradient: LinearGradient(colors: [brand, brandDark], begin: Alignment.topLeft, end: Alignment.bottomRight)))),
                  if (coverUrl != null) Positioned.fill(child: Opacity(opacity: 0.3, child: NetImage(coverUrl, height: 220))),
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('SHARED ITINERARY · READ ONLY', style: TextStyle(color: brandLight, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1)),
                      const SizedBox(height: 8),
                      Text(str(trip['title']), style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Wrap(spacing: 18, runSpacing: 4, children: [
                        _meta(Icons.place_outlined, '${str(trip['destination'])}, ${countryName(str(trip['country']))}'),
                        _meta(Icons.calendar_today_outlined, '${formatDate(start)} – ${formatDate(end)}'),
                        if (members.isNotEmpty) _meta(Icons.group_outlined, members.join(', ')),
                      ]),
                      const SizedBox(height: 16),
                      _pdfButton(onBrand: true),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 24),
              LayoutBuilder(builder: (context, c) {
                const gap = 16.0;
                final columns = desktop || c.maxWidth >= 720 ? 2 : 1;
                final width = (c.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(spacing: gap, runSpacing: gap, children: [for (final d in dayCards) SizedBox(width: width, child: d), if (notScheduled != null) SizedBox(width: width, child: notScheduled)]);
              }),
              const SizedBox(height: 24),
              const Center(child: Text('Planned with Trip Planner', style: TextStyle(color: muted, fontSize: 12))),
            ]),
          ),
        ]);
      } else {
        body = ListView(padding: const EdgeInsets.all(16), children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(gradient: const LinearGradient(colors: [brand, brandDark]), borderRadius: BorderRadius.circular(14)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('SHARED ITINERARY · READ ONLY', style: TextStyle(color: brandLight, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1)),
                    const SizedBox(height: 6),
                    Text(str(trip['title']), style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Text('${str(trip['destination'])}, ${countryName(str(trip['country']))}', style: const TextStyle(color: Colors.white)),
                    Text('${formatDate(start)} – ${formatDate(end)}', style: const TextStyle(color: Colors.white)),
                    if (members.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('With ${members.join(', ')}', style: const TextStyle(color: Colors.white70, fontSize: 13))),
                  ]),
                ),
                const SizedBox(height: 12),
                ...dayCards,
                if (notScheduled != null) ...[const SizedBox(height: 8), notScheduled],
              ]),
            ),
          ),
        ]);
      }
    }

    if (web) {
      // the public page lives outside the app shell: a small bar of its own, like the PWA header
      return Scaffold(
        body: Column(children: [
          Container(
            height: 56,
            decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: line))),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: pageMaxWidth),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => context.go('/'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(8)),
                            child: const Icon(Icons.map_outlined, size: 18, color: Colors.white),
                          ),
                          const SizedBox(width: 10),
                          Text('Trip Planner', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: brandDark)),
                        ]),
                      ),
                    ),
                    const Spacer(),
                    TextButton(onPressed: () => context.go('/trips'), child: const Text('Open the app')),
                  ]),
                ),
              ),
            ),
          ),
          Expanded(child: body),
        ]),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Shared trip'),
        actions: [
          if (trip != null)
            IconButton(
              tooltip: 'Download PDF',
              onPressed: _pdfBusy ? null : _downloadPdf,
              icon: _pdfBusy ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.picture_as_pdf_outlined),
            ),
        ],
      ),
      body: SafeArea(child: body),
    );
  }

  Widget _meta(IconData icon, String text) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: Colors.white70),
        const SizedBox(width: 6),
        Flexible(child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 14))),
      ]);
}

class _DayCard extends StatelessWidget {
  const _DayCard({required this.day, required this.date, required this.places});

  final int day;
  final DateTime date;
  final List<Place> places;

  @override
  Widget build(BuildContext context) {
    places.sort((a, b) => a.order - b.order);
    return Padding(
      padding: EdgeInsets.only(bottom: isWebLayout(context) ? 0 : 10),
      child: SectionCard(
        title: 'Day $day · ${formatDate(date, pattern: 'EEE d MMM')}',
        child: places.isEmpty
            ? const Text('Free day - nothing planned yet.', style: TextStyle(color: muted))
            : Column(children: [
                for (var i = 0; i < places.length; i++)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: CircleAvatar(radius: 12, backgroundColor: dayColor(day), child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12))),
                    title: Text(places[i].name),
                    subtitle: Text([if (places[i].startTime != null) places[i].startTime!, formatMinutes(places[i].durationMin), capitalize(places[i].category)].join(' · ')),
                  ),
              ]),
      ),
    );
  }
}
