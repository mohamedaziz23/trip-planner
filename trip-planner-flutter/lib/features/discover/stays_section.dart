import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_exception.dart';
import '../../core/data/data_providers.dart';
import '../../core/models/trip.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/format.dart';
import 'discover_models.dart';
import 'discover_repository.dart';

/// Everything about where to sleep, in one card.
///
/// The traveller asks the same question ("where do I stay?") in two ways, so both live here behind
/// one switch instead of two cards that look alike:
///   * [_Mode.area] — browse the places around the destination, filtered by kind, radius and price.
///   * [_Mode.nightly] — let the server pick one stay per day, anchored to that day's places.
///
/// Both read real OpenStreetMap places; the nightly prices are AI estimates, and the card says so
/// rather than implying quoted rates.
class StaysSection extends ConsumerStatefulWidget {
  const StaysSection({super.key, required this.trip});

  final Trip trip;

  @override
  ConsumerState<StaysSection> createState() => _StaysSectionState();
}

enum _Mode { area, nightly }

const _kinds = <(String?, String)>[(null, 'Everything'), ('hotel', 'Hotels'), ('hostel', 'Hostels'), ('apartment', 'Apartments')];
const _radii = <double>[2, 5, 10, 20];

class _StaysSectionState extends ConsumerState<StaysSection> {
  _Mode _mode = _Mode.area;
  String? _kind;
  double _radius = 5;

  /// Price level asked for. In [_Mode.area] null means "show everything" and skips the AI price
  /// estimate; [_Mode.nightly] always needs one, so switching to it picks a band.
  String? _band;

  /// Each mode runs its own search, so each remembers whether it has been started.
  final Set<_Mode> _started = {};

  /// Days already added from the night-by-night list, so the tile can show a tick instead of a button.
  final Set<int> _added = {};

  @override
  void initState() {
    super.initState();
    // the trip's own accommodation preference is the first filter, when the API knows that kind
    final preferred = widget.trip.preferences.accommodation;
    _kind = _kinds.any((k) => k.$1 == preferred) ? preferred : null;
  }

  ({String tripId, double radiusKm, String? kind, String? band}) get _hotelQuery =>
      (tripId: widget.trip.id, radiusKm: _radius, kind: _kind, band: _band);

  ({String tripId, String band}) get _stayQuery => (tripId: widget.trip.id, band: _band ?? 'budget');

  void _switchTo(_Mode mode) {
    setState(() {
      _mode = mode;
      // the night-by-night search cannot run without a price level
      if (mode == _Mode.nightly) _band ??= 'budget';
    });
  }

  void _pickBand(String? band) {
    setState(() {
      _band = band;
      _added.clear();
    });
  }

  Future<void> _open(String url) async {
    final full = url.startsWith('http') ? url : 'https://$url';
    if (!await launchUrl(Uri.parse(full), mode: LaunchMode.externalApplication)) {
      toast('The link could not be opened', error: true);
    }
  }

  Future<void> _addHotel(HotelSuggestion hotel) async {
    try {
      await addHotelToItinerary(ref, widget.trip, hotel);
      toast('${hotel.name} added to the itinerary (no day yet)');
    } catch (e) {
      toast(errorMessage(e), error: true);
    }
  }

  Future<void> _addDay(DayStay entry) async {
    final stay = entry.stay;
    if (stay == null) return;
    try {
      await addHotelToItinerary(ref, widget.trip, stay, day: entry.day);
      setState(() => _added.add(entry.day));
      toast('${stay.name} added to day ${entry.day}');
    } catch (e) {
      toast(errorMessage(e), error: true);
    }
  }

  Future<void> _addAll(List<DayStay> days) async {
    var n = 0;
    for (final e in days) {
      if (e.stay == null || _added.contains(e.day)) continue;
      try {
        await addHotelToItinerary(ref, widget.trip, e.stay!, day: e.day);
        _added.add(e.day);
        n++;
      } catch (err) {
        toast(errorMessage(err), error: true);
        break;
      }
    }
    if (mounted) setState(() {});
    if (n > 0) toast('Added a place to stay to $n day${n == 1 ? '' : 's'}');
  }

  void _searchAgain() {
    if (_mode == _Mode.area) {
      ref.invalidate(hotelsProvider(_hotelQuery));
    } else {
      ref.invalidate(dayStaysProvider(_stayQuery));
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    final nightly = _mode == _Mode.nightly;

    return SectionCard(
      title: 'Where to stay',
      subtitle: nightly
          ? 'A stay for each day, near what you planned that day'
          : 'Places to stay around ${widget.trip.destination}, from OpenStreetMap',
      trailing: _started.contains(_mode)
          ? IconButton(
              tooltip: nightly ? 'Choose again' : 'Search again',
              onPressed: online ? _searchAgain : null,
              icon: const Icon(Icons.refresh),
            )
          : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<_Mode>(
            segments: const [
              ButtonSegment(value: _Mode.area, label: Text('Around the destination'), icon: Icon(Icons.explore_outlined, size: 16)),
              ButtonSegment(value: _Mode.nightly, label: Text('Night by night'), icon: Icon(Icons.hotel_outlined, size: 16)),
            ],
            selected: {_mode},
            showSelectedIcon: false,
            onSelectionChanged: (s) => _switchTo(s.first),
          ),
        ),
        const SizedBox(height: 12),
        if (!nightly) ...[
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (value, label) in _kinds)
              ChoiceChip(
                label: Text(label),
                selected: _kind == value,
                onSelected: (_) => setState(() => _kind = value),
              ),
          ]),
          const SizedBox(height: 10),
        ],
        Text(
          nightly ? 'How much do you want to spend a night?' : 'Price level',
          style: const TextStyle(color: muted, fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          // "any price" only makes sense when browsing: a night-by-night plan has to pick a level
          if (!nightly)
            ChoiceChip(
              label: const Text('Any price'),
              selected: _band == null,
              onSelected: (_) => _pickBand(null),
            ),
          for (final b in priceBands)
            ChoiceChip(
              label: Text(priceBandLabels[b] ?? b),
              selected: _band == b,
              onSelected: (_) => _pickBand(b),
            ),
        ]),
        const SizedBox(height: 8),
        if (!nightly)
          Row(children: [
            const Text('Within', style: TextStyle(color: muted, fontSize: 13)),
            const SizedBox(width: 8),
            DropdownButton<double>(
              value: _radius,
              underline: const SizedBox.shrink(),
              items: [for (final r in _radii) DropdownMenuItem(value: r, child: Text('${r.toInt()} km'))],
              onChanged: (v) => setState(() => _radius = v ?? 5),
            ),
            const Spacer(),
            if (!_started.contains(_Mode.area))
              FilledButton.icon(
                onPressed: online ? () => setState(() => _started.add(_Mode.area)) : null,
                icon: const Icon(Icons.search, size: 18),
                label: const Text('Search'),
              ),
          ])
        else if (!_started.contains(_Mode.nightly))
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: online ? () => setState(() => _started.add(_Mode.nightly)) : null,
              icon: const Icon(Icons.hotel_outlined, size: 18),
              label: const Text('Choose a stay for each day'),
            ),
          ),
        if (!online && !_started.contains(_mode))
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              nightly ? 'Choosing a place to stay needs a connection.' : 'Looking for places to stay needs a connection.',
              style: const TextStyle(color: muted, fontSize: 13),
            ),
          ),
        if (_started.contains(_mode)) ...[
          const SizedBox(height: 12),
          if (nightly) _nightlyResults() else _areaResults(),
        ],
      ]),
    );
  }

  Widget _areaResults() {
    final query = _hotelQuery;
    return ref.watch(hotelsProvider(query)).when(
          loading: () => const LoadingBlock(label: 'Looking around the destination…'),
          error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: () => ref.invalidate(hotelsProvider(query))),
          data: (result) => result.items.isEmpty
              ? const EmptyState(
                  icon: Icons.hotel_outlined,
                  title: 'Nothing mapped here yet',
                  message: 'OpenStreetMap has no place to stay in this area. Try a wider radius or another kind of stay.',
                )
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (result.band != null && !result.pricesEstimated)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(10)),
                        child: const Text(
                          'Prices could not be estimated just now, so this list is NOT filtered by price level. Try again in a moment.',
                          style: TextStyle(fontSize: 12, color: Color(0xFF78350F), fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  for (final h in result.items)
                    _HotelTile(hotel: h, currency: widget.trip.baseCurrency, onOpen: _open, onAdd: () => _addHotel(h)),
                  const SizedBox(height: 8),
                  Text(
                    result.pricesEstimated
                        ? 'Places from OpenStreetMap contributors; the nightly prices are AI estimates for your dates and party, not quoted rates. Check the site before booking.'
                        : 'From OpenStreetMap contributors. It has no prices and no availability: check the hotel’s own site to book.',
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                ]),
        );
  }

  Widget _nightlyResults() {
    final query = _stayQuery;
    return ref.watch(dayStaysProvider(query)).when(
          loading: () => const LoadingBlock(label: 'Looking for a bed for every night…'),
          error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: () => ref.invalidate(dayStaysProvider(query))),
          data: (result) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Text(
                  '${result.nights} night${result.nights == 1 ? '' : 's'} · ${priceBandLabels[result.band] ?? result.band}',
                  style: const TextStyle(color: muted, fontSize: 13),
                ),
              ),
              TextButton.icon(
                onPressed: () => _addAll(result.days),
                icon: const Icon(Icons.playlist_add, size: 18),
                label: const Text('Add them all'),
              ),
            ]),
            const SizedBox(height: 4),
            for (final e in result.days)
              _DayStayTile(entry: e, currency: result.currency, added: _added.contains(e.day), onAdd: () => _addDay(e)),
            const SizedBox(height: 4),
            const Text(
              'Real places from OpenStreetMap; the nightly prices are AI estimates for your dates and party, not quoted rates.',
              style: TextStyle(color: muted, fontSize: 12),
            ),
          ]),
        );
  }
}

class _HotelTile extends StatelessWidget {
  const _HotelTile({required this.hotel, required this.currency, required this.onOpen, required this.onAdd});

  final HotelSuggestion hotel;
  final String currency;
  final void Function(String url) onOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: line), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(hotel.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Row(children: [
                Text(capitalize(hotel.kindLabel), style: const TextStyle(color: muted, fontSize: 13)),
                if (hotel.stars != null) ...[
                  const SizedBox(width: 8),
                  for (var i = 0; i < hotel.stars!; i++) const Icon(Icons.star, size: 13, color: Color(0xFFD97706)),
                ],
                const SizedBox(width: 8),
                Text('${hotel.distanceKm} km from the centre', style: const TextStyle(color: muted, fontSize: 13)),
              ]),
              if (hotel.address.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(hotel.address, style: const TextStyle(color: muted, fontSize: 12)),
              ],
            ]),
          ),
          if (hotel.pricePerNight != null)
            Padding(
              padding: const EdgeInsets.only(left: 8, top: 2),
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text('~${formatMoney(hotel.pricePerNight!, currency)}', style: const TextStyle(fontWeight: FontWeight.w800, color: brandDark)),
                const Text('a night, estimated', style: TextStyle(color: muted, fontSize: 11)),
                if (hotel.band != null)
                  Text(priceBandLabels[hotel.band!] ?? hotel.band!, style: const TextStyle(color: muted, fontSize: 11, fontWeight: FontWeight.w600)),
              ]),
            ),
          IconButton(
            tooltip: 'Add to the itinerary',
            onPressed: onAdd,
            icon: const Icon(Icons.add_location_alt_outlined, color: brandDark),
          ),
        ]),
        if (hotel.website.isNotEmpty || hotel.phone.isNotEmpty) ...[
          const SizedBox(height: 4),
          Wrap(spacing: 8, children: [
            if (hotel.website.isNotEmpty)
              TextButton.icon(
                onPressed: () => onOpen(hotel.website),
                icon: const Icon(Icons.open_in_new, size: 15),
                label: const Text('Website'),
              ),
            if (hotel.phone.isNotEmpty)
              TextButton.icon(
                onPressed: () => onOpen('tel:${hotel.phone}'),
                icon: const Icon(Icons.call_outlined, size: 15),
                label: Text(hotel.phone),
              ),
          ]),
        ],
      ]),
    );
  }
}

class _DayStayTile extends StatelessWidget {
  const _DayStayTile({required this.entry, required this.currency, required this.added, required this.onAdd});

  final DayStay entry;
  final String currency;
  final bool added;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final stay = entry.stay;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: line), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: brandLight, borderRadius: BorderRadius.circular(999)),
            child: Text('Day ${entry.day}', style: const TextStyle(color: brandDark, fontWeight: FontWeight.w700, fontSize: 12)),
          ),
          const SizedBox(width: 8),
          if (entry.date != null) Text(formatDate(entry.date), style: const TextStyle(color: muted, fontSize: 12)),
          const Spacer(),
          if (entry.area.isNotEmpty)
            Flexible(
              child: Text('near ${entry.area}', style: const TextStyle(color: muted, fontSize: 12), overflow: TextOverflow.ellipsis),
            ),
        ]),
        const SizedBox(height: 8),
        if (stay == null)
          const Text('No place to stay was found for this day.', style: TextStyle(color: muted))
        else
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(stay.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  [
                    capitalize(stay.kindLabel),
                    if (stay.stars != null) '${stay.stars}★',
                    '${stay.distanceKm} km from that day’s places',
                  ].join(' · '),
                  style: const TextStyle(color: muted, fontSize: 13),
                ),
                if (entry.reason.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(entry.reason, style: const TextStyle(color: muted, fontSize: 12)),
                ],
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (stay.pricePerNight != null) ...[
                Text('~${formatMoney(stay.pricePerNight!, currency)}', style: const TextStyle(fontWeight: FontWeight.w800, color: brandDark)),
                const Text('a night, estimated', style: TextStyle(color: muted, fontSize: 11)),
              ],
              added
                  ? const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Icon(Icons.check_circle, color: brand, semanticLabel: 'Added to this day'),
                    )
                  : IconButton(
                      tooltip: 'Add to day ${entry.day}',
                      onPressed: onAdd,
                      icon: const Icon(Icons.add_circle_outline, color: brandDark),
                    ),
            ]),
          ]),
      ]),
    );
  }
}
