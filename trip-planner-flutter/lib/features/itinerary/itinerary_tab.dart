import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/db/local_db.dart';
import '../../core/models/trip.dart';
import '../../core/models/trip_docs.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import '../../core/util/object_id.dart';
import 'day_section.dart';
import 'itinerary_chat.dart';
import 'itinerary_logic.dart';
import 'place_form.dart';
import 'trip_map.dart';
import 'web_tab_body.dart';

/// Itinerary tab of a trip: map, day filter and the places grouped by day.
/// Counterpart of `trip-planner-web/src/app/trips/[id]/itinerary/page.tsx`.
class ItineraryTab extends ConsumerStatefulWidget {
  const ItineraryTab({super.key, required this.trip});

  final Trip trip;

  @override
  ConsumerState<ItineraryTab> createState() => _ItineraryTabState();
}

class _ItineraryTabState extends ConsumerState<ItineraryTab> {
  final _scroll = ScrollController();
  int _filter = kFilterAll;
  MapFocus? _focus;

  /// Road routes fetched from the API, by day.
  Map<int, DayRoute> _routes = {};
  String _loadedRouteKey = '';
  int _routeToken = 0;
  Timer? _routeTimer;

  Trip get trip => widget.trip;

  @override
  void initState() {
    super.initState();
    ref.listenManual(placesProvider(trip.id), (_, _) => _scheduleRoutes(), fireImmediately: true);
    ref.listenManual(onlineProvider, (_, _) => _scheduleRoutes());
  }

  @override
  void dispose() {
    _routeTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ routes (online only)
  void _scheduleRoutes() {
    _routeTimer?.cancel();
    _routeTimer = Timer(const Duration(milliseconds: 300), _loadRoutes);
  }

  Future<void> _loadRoutes() async {
    if (!mounted || !ref.read(onlineProvider)) return;
    final places = ref.read(placesProvider(trip.id)).value;
    if (places == null) return;
    final byDay = groupByDay(places);
    final key = routeKey(byDay);
    if (key == _loadedRouteKey) return;
    final token = ++_routeToken;
    final wanted = byDay.keys.whereType<int>().where((d) => byDay[d]!.length > 1).toList()..sort();
    final api = ref.read(apiClientProvider);
    var complete = true;
    final fetched = await Future.wait(wanted.map((day) async {
      try {
        return DayRoute.fromJson(asMap(await api.get('/trips/${trip.id}/route', query: {'day': day})));
      } catch (_) {
        complete = false; // offline or API error: straight-line estimates are shown
        return null;
      }
    }));
    if (!mounted || token != _routeToken) return;
    setState(() {
      _routes = {for (final r in fetched.whereType<DayRoute>()) r.day: r};
      _loadedRouteKey = complete ? key : '';
    });
  }

  // ------------------------------------------------------------------ writes (offline-first)
  Map<int?, List<Place>> _byDayNow() => groupByDay(ref.read(placesProvider(trip.id)).value ?? const <Place>[]);

  Future<void> _save(PlaceValues values, Place? editing) async {
    final sync = ref.read(syncProvider.notifier);
    final byDay = _byDayNow();
    final payload = values.toPayload();
    if (editing != null) {
      final changes = {...payload};
      if (values.day != editing.day) changes['order'] = nextOrder(byDay[values.day]);
      await sync.updateDoc(Entity.places, trip.id, editing.id, changes);
      toast('Place saved');
    } else {
      final full = {...payload, 'order': nextOrder(byDay[values.day])};
      await sync.createDoc(Entity.places, trip.id, {'_id': objectId(), 'trip': trip.id, ...full}, full);
      toast('Place added');
    }
  }

  Future<void> _delete(Place place) async {
    final ok = await confirmDialog(context, title: 'Delete place', message: 'Delete "${place.name}" from the itinerary?', confirmLabel: 'Delete', destructive: true);
    if (!ok || !mounted) return;
    try {
      await ref.read(syncProvider.notifier).deleteDoc(Entity.places, trip.id, place.id);
      toast('Place deleted');
    } catch (e) {
      toast(errorMessage(e), error: true);
    }
  }

  Future<void> _move(Place place) async {
    final target = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Move to day'),
        children: [
          for (var d = 1; d <= trip.days; d++) _dayOption(ctx, d, place),
          _dayOption(ctx, 0, place),
        ],
      ),
    );
    if (target == null || !mounted || target == (place.day ?? 0)) return;
    await _moveTo(place, target == 0 ? null : target);
  }

  Future<void> _moveTo(Place place, int? day) async {
    try {
      await ref.read(syncProvider.notifier).updateDoc(Entity.places, trip.id, place.id, {'day': day, 'order': nextOrder(_byDayNow()[day])});
    } catch (e) {
      toast(errorMessage(e), error: true);
    }
  }

  Widget _dayOption(BuildContext ctx, int d, Place place) {
    final current = (place.day ?? 0) == d;
    return SimpleDialogOption(
      onPressed: () => Navigator.of(ctx).pop(d),
      child: Row(children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: dayColor(d == 0 ? null : d), shape: BoxShape.circle)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            d == 0 ? 'Unscheduled' : 'Day $d · ${formatDate(dayDate(trip.startDate, d), pattern: 'EEE d MMM')}',
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: current ? FontWeight.w700 : FontWeight.w400),
          ),
        ),
        if (current) const Icon(Icons.check, size: 18, color: brand),
      ]),
    );
  }

  Future<void> _reorder(int? day, int oldIndex, int newIndex) async {
    final list = _byDayNow()[day] ?? const <Place>[];
    final changes = reorderChanges(list, oldIndex, newIndex);
    if (changes.isEmpty) return;
    final sync = ref.read(syncProvider.notifier);
    try {
      await Future.wait([for (final e in changes.entries) sync.updateDoc(Entity.places, trip.id, e.key, {'order': e.value})]);
    } catch (e) {
      toast(errorMessage(e), error: true);
    }
  }

  // ------------------------------------------------------------------ ui actions
  Future<void> _openForm({Place? place, int? day}) {
    final existing = ref.read(placesProvider(trip.id)).value ?? const <Place>[];
    return showFormSheet<void>(
      context,
      title: place == null ? 'Add a place' : 'Edit place',
      wide: true,
      builder: (_) => PlaceForm(
        initial: place,
        days: trip.days,
        defaultDay: day,
        currency: trip.baseCurrency,
        existing: existing,
        onSubmit: (values) => _save(values, place),
      ),
    );
  }

  int? get _defaultDay => _filter > 0 ? _filter : (_filter == kFilterUnscheduled ? null : 1);

  void _focusOn(Place p) {
    setState(() => _focus = MapFocus(p.lat, p.lng, placeId: p.id));
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    }
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final places = ref.watch(placesProvider(trip.id));
    final online = ref.watch(onlineProvider);
    if (isWebLayout(context)) {
      return places.when(
        loading: () => const LoadingBlock(label: 'Loading itinerary...'),
        error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: () => ref.invalidate(placesProvider(trip.id))),
        data: (list) => _webContent(list, online),
      );
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: Column(mainAxisSize: MainAxisSize.min, children: [
        FloatingActionButton.small(
          heroTag: 'itinerary-chat',
          onPressed: online ? () => showItineraryChat(context, trip) : null,
          tooltip: 'Change the itinerary by asking',
          child: const Icon(Icons.auto_awesome),
        ),
        const SizedBox(height: 10),
        FloatingActionButton.extended(
          heroTag: 'itinerary-add',
          onPressed: () => _openForm(day: _defaultDay),
          icon: const Icon(Icons.add_location_alt_outlined),
          label: const Text('Add place'),
        ),
      ]),
      body: places.when(
        loading: () => const LoadingBlock(label: 'Loading itinerary...'),
        error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: () => ref.invalidate(placesProvider(trip.id))),
        data: (list) => _content(list, online),
      ),
    );
  }

  Widget _content(List<Place> places, bool online) {
    final byDay = groupByDay(places);
    final visible = orderedPlaces(byDay).where((p) => matchesFilter(_filter, p.day)).toList();
    final mapRoutes = [
      for (final d in (byDay.keys.whereType<int>().toList()..sort()))
        if (byDay[d]!.length > 1 && matchesFilter(_filter, d))
          MapRoute(day: d, points: [for (final (lat, lng) in routeGeometry(_routes[d], byDay[d]!)) LatLng(lat, lng)]),
    ];
    final shownDays = <int?>[for (var d = 1; d <= trip.days; d++) d, null].where((d) => matchesFilter(_filter, d)).toList();

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            TripMap(
              places: visible,
              routes: mapRoutes,
              focus: _focus,
              onSelect: (p) => _openForm(place: p, day: p.day),
            ),
            if (!online)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Offline: travel times are estimates', style: TextStyle(color: muted, fontSize: 12)),
              ),
            const SizedBox(height: 12),
            const Text('Filter by day', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            const SizedBox(height: 6),
            _filterChips(),
            const SizedBox(height: 16),
            if (places.isEmpty)
              EmptyState(
                icon: Icons.place_outlined,
                title: 'No places yet',
                message: 'Search for a landmark or pick a point on the map, then assign it to a day.',
                action: FilledButton.icon(onPressed: () => _openForm(day: _defaultDay), icon: const Icon(Icons.add), label: const Text('Add the first place')),
              )
            else
              for (final day in shownDays)
                if (day != null || (byDay[null] ?? const <Place>[]).isNotEmpty) ...[
                  _section(day, byDay[day] ?? const <Place>[]),
                  const SizedBox(height: 16),
                ],
          ],
        ),
      ),
    );
  }

  Widget _section(int? day, List<Place> list) {
    final legs = day == null ? const DayLegs([], true) : legsFor(_routes[day], list);
    return DaySection(
      day: day,
      date: day == null ? null : dayDate(trip.startDate, day),
      places: list,
      legs: legs.legs,
      estimated: legs.estimated,
      onAdd: () => _openForm(day: day),
      onEdit: (p) => _openForm(place: p, day: p.day),
      onDelete: _delete,
      onMove: _move,
      onFocus: _focusOn,
      onReorder: (o, n) => _reorder(day, o, n),
      days: trip.days,
      onMoveToDay: _moveTo,
    );
  }

  // ------------------------------------------------------------------ web layout (PWA)
  /// PWA layout: on desktop a 2-column grid (sticky chips + map | itinerary list), below it one column.
  Widget _webContent(List<Place> places, bool online) {
    final byDay = groupByDay(places);
    final visible = orderedPlaces(byDay).where((p) => matchesFilter(_filter, p.day)).toList();
    final mapRoutes = [
      for (final d in (byDay.keys.whereType<int>().toList()..sort()))
        if (byDay[d]!.length > 1 && matchesFilter(_filter, d))
          MapRoute(day: d, points: [for (final (lat, lng) in routeGeometry(_routes[d], byDay[d]!)) LatLng(lat, lng)]),
    ];
    final shownDays = <int?>[for (var d = 1; d <= trip.days; d++) d, null].where((d) => matchesFilter(_filter, d)).toList();
    final desktop = isDesktopLayout(context);

    Widget mapBlock(double height) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _filterChips(wrap: true),
          const SizedBox(height: 12),
          TripMap(places: visible, routes: mapRoutes, focus: _focus, onSelect: (p) => _openForm(place: p, day: p.day), height: height),
          if (!online)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Offline: map tiles you already viewed are available; travel times are straight-line estimates.', style: TextStyle(color: muted, fontSize: 12)),
            ),
        ]);

    final listChildren = <Widget>[
      Row(children: [
        Expanded(child: Text('Itinerary', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: ink))),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: webSmallButton, padding: const EdgeInsets.symmetric(horizontal: 14)),
          onPressed: online ? () => showItineraryChat(context, trip) : null,
          icon: const Icon(Icons.auto_awesome, size: 18),
          label: const Text('Ask to change'),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: webSmallButton, padding: const EdgeInsets.symmetric(horizontal: 14)),
          onPressed: () => _openForm(day: _filter > 0 ? _filter : 1),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Add place'),
        ),
      ]),
      const SizedBox(height: 20),
      if (places.isEmpty)
        Card(
          child: EmptyState(
            icon: Icons.place_outlined,
            title: 'No places yet',
            message: 'Search for a landmark or click on the map, then assign it to a day.',
            action: FilledButton(onPressed: () => _openForm(day: 1), child: const Text('Add the first place')),
          ),
        )
      else
        for (final day in shownDays)
          if (day != null || (byDay[null] ?? const <Place>[]).isNotEmpty) ...[
            _section(day, byDay[day] ?? const <Place>[]),
            const SizedBox(height: 20),
          ],
    ];

    if (!desktop) {
      return WebTabBody(
        controller: _scroll,
        children: [mapBlock(400), const SizedBox(height: 24), ...listChildren],
      );
    }

    // Desktop: the left column stays put while the right column scrolls (like `lg:sticky`).
    return Material(
      type: MaterialType.transparency,
      child: LayoutBuilder(builder: (context, constraints) {
        final bounded = constraints.hasBoundedHeight;
        final mapHeight = bounded ? (constraints.maxHeight - 100).clamp(320.0, 520.0) : 520.0;
        const padding = EdgeInsets.fromLTRB(0, 16, 0, 32);
        final left = bounded ? SingleChildScrollView(padding: padding, child: mapBlock(mapHeight)) : Padding(padding: padding, child: mapBlock(mapHeight));
        final right = SizedBox(
          width: 420,
          child: bounded
              ? ListView(padding: padding, children: listChildren)
              : Padding(padding: padding, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: listChildren)),
        );
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: left),
          const SizedBox(width: 24),
          right,
        ]);
      }),
    );
  }

  Widget _filterChips({bool wrap = false}) {
    Widget chip({required int value, required Widget label, required String semantics}) {
      final selected = _filter == value;
      return Padding(
        padding: EdgeInsets.only(right: wrap ? 0 : 8),
        child: Semantics(
          label: semantics,
          child: ChoiceChip(
            selected: selected,
            showCheckmark: false,
            label: DefaultTextStyle.merge(style: TextStyle(color: selected ? Colors.white : ink, fontWeight: FontWeight.w600), child: label),
            onSelected: (_) => setState(() => _filter = value),
          ),
        ),
      );
    }

    final chips = <Widget>[
      chip(value: kFilterAll, label: const Text('All days'), semantics: 'Show all days'),
      for (var d = 1; d <= trip.days; d++)
        chip(
          value: d,
          semantics: 'Show day $d',
          label: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: dayColor(d), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)),
            ),
            const SizedBox(width: 6),
            Text('Day $d'),
          ]),
        ),
      chip(value: kFilterUnscheduled, label: const Text('Unscheduled'), semantics: 'Show unscheduled places'),
    ];
    if (wrap) return Wrap(spacing: 8, runSpacing: 8, children: chips);
    return SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: chips));
  }
}
