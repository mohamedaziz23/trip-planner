import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/models/trip.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import 'discover_models.dart';
import 'discover_repository.dart';

/// Flights to the destination: the traveller types where they leave from, the AI estimates the
/// airlines, the times and a price range, and the real booking sites are one tap away.
///
/// The estimate is clearly labelled: no fare here is bookable, and the app never pretends it is.
class FlightsSection extends ConsumerStatefulWidget {
  const FlightsSection({super.key, required this.trip});

  final Trip trip;

  @override
  ConsumerState<FlightsSection> createState() => _FlightsSectionState();
}

class _FlightsSectionState extends ConsumerState<FlightsSection> {
  late final TextEditingController _origin;

  /// The search that is currently shown; null until the traveller asks for one.
  FlightQuery? _query;
  String? _error;

  @override
  void initState() {
    super.initState();
    // the home country of the profile is a sensible first guess; the traveller corrects it
    _origin = TextEditingController(text: countryName(ref.read(authProvider).user?.homeCountry));
  }

  @override
  void dispose() {
    _origin.dispose();
    super.dispose();
  }

  void _search() {
    final origin = _origin.text.trim();
    if (origin.length < 2) {
      setState(() => _error = 'Where do you fly from?');
      return;
    }
    setState(() {
      _error = null;
      _query = (tripId: widget.trip.id, origin: origin);
    });
  }

  Future<void> _open(String url) async {
    if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      toast('The link could not be opened', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    final query = _query;

    return SectionCard(
      title: 'Flights',
      subtitle: 'From where you leave to ${widget.trip.destination}, ${formatDate(widget.trip.startDate)} – ${formatDate(widget.trip.endDate)}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              controller: _origin,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) {
                if (online) _search();
              },
              decoration: InputDecoration(
                labelText: 'Flying from',
                hintText: 'City or airport, e.g. Paris',
                prefixIcon: const Icon(Icons.flight_takeoff),
                errorText: _error,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: FilledButton.icon(
              onPressed: online ? _search : null,
              icon: const Icon(Icons.search, size: 18),
              label: const Text('Search'),
            ),
          ),
        ]),
        if (!online)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text('Searching flights needs a connection.', style: TextStyle(color: muted, fontSize: 13)),
          ),
        if (query != null) ...[
          const SizedBox(height: 16),
          ref.watch(flightsProvider(query)).when(
                loading: () => const LoadingBlock(label: 'Looking for flights…'),
                error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: () => ref.invalidate(flightsProvider(query))),
                data: (result) => _Results(result: result, onOpen: _open),
              ),
        ],
      ]),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.result, required this.onOpen});

  final FlightSuggestions result;
  final void Function(String url) onOpen;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Icon(Icons.flight, size: 18, color: brandDark),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            '${result.origin.label}  →  ${result.destination.label}',
            style: const TextStyle(fontWeight: FontWeight.w700),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ]),
      const SizedBox(height: 4),
      Text(
        '${result.departDate} → ${result.returnDate} · ${result.adults} adult${result.adults == 1 ? '' : 's'}',
        style: const TextStyle(color: muted, fontSize: 13),
      ),
      const SizedBox(height: 12),
      const _EstimateNotice(),
      const SizedBox(height: 12),
      if (result.options.isEmpty)
        const Text(
          'No airline was found for this route. Try a bigger city nearby, or open one of the searches below.',
          style: TextStyle(color: muted),
        )
      else
        for (final o in result.options) _OptionTile(option: o, currency: result.currency),
      if (result.links.isNotEmpty) ...[
        const SizedBox(height: 12),
        const Text('Book on', style: TextStyle(color: muted, fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final link in result.links)
              OutlinedButton.icon(
                onPressed: () => onOpen(link.url),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(link.label),
              ),
          ],
        ),
      ],
    ]);
  }
}

/// Says plainly that the prices below are a model's estimate, not a fare.
class _EstimateNotice extends StatelessWidget {
  const _EstimateNotice();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(10)),
        child: const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline, size: 16, color: Color(0xFF78350F)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Estimated by the AI, not live fares. Airlines, times and prices are typical for this route — check the real price before booking.',
              style: TextStyle(fontSize: 12, color: Color(0xFF78350F), fontWeight: FontWeight.w600),
            ),
          ),
        ]),
      );
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({required this.option, required this.currency});

  final FlightOption option;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final times = [option.departTime, option.arriveTime].where((t) => t.isNotEmpty).join(' → ');
    final price = option.priceMin == option.priceMax
        ? formatMoney(option.priceMin, currency)
        : '${formatMoney(option.priceMin, currency)} – ${formatMoney(option.priceMax, currency)}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: line), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(option.airline, style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                [
                  option.isDirect ? 'Direct' : '${option.stops} stop${option.stops == 1 ? '' : 's'}',
                  formatMinutes(option.durationMin),
                  if (times.isNotEmpty) times,
                ].join(' · '),
                style: const TextStyle(color: muted, fontSize: 13),
              ),
            ]),
          ),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('~$price', style: const TextStyle(fontWeight: FontWeight.w800, color: brandDark)),
            const Text('per adult, return', style: TextStyle(color: muted, fontSize: 11)),
          ]),
        ]),
        if (option.note.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(option.note, style: const TextStyle(color: muted, fontSize: 12)),
        ],
      ]),
    );
  }
}
