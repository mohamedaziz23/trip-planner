import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/data/data_providers.dart';
import '../../core/models/trip.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/format.dart';
import 'discover_models.dart';
import 'discover_repository.dart';

/// What to do on each day of the trip. Unlike the AI plan, which fills the whole trip at once,
/// this only proposes: the traveller adds the ideas they like, one by one, to the right day.
class IdeasSection extends ConsumerStatefulWidget {
  const IdeasSection({super.key, required this.trip});

  final Trip trip;

  @override
  ConsumerState<IdeasSection> createState() => _IdeasSectionState();
}

class _IdeasSectionState extends ConsumerState<IdeasSection> {
  bool _started = false;

  /// Ideas already added, by "day/name", so the button can say so without a reload.
  final Set<String> _added = {};

  Future<void> _add(DayIdea idea, int day) async {
    try {
      await addIdeaToItinerary(ref, widget.trip, idea, day);
      setState(() => _added.add('$day/${idea.name}'));
      toast('${idea.name} added to day $day');
    } catch (e) {
      toast(errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    final tripId = widget.trip.id;

    return SectionCard(
      title: 'What to do, day by day',
      subtitle: '${widget.trip.days} days in ${widget.trip.destination}',
      trailing: _started
          ? IconButton(
              tooltip: 'Suggest again',
              onPressed: online ? () => ref.invalidate(dayIdeasProvider(tripId)) : null,
              icon: const Icon(Icons.refresh),
            )
          : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!_started)
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text(
              'Ideas for each day of the trip, chosen for your dates, your travellers and what you like doing. '
              'Nothing is added to the itinerary until you pick it.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton.icon(
                onPressed: online ? () => setState(() => _started = true) : null,
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: const Text('Suggest activities'),
              ),
            ),
            if (!online)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('Suggesting activities needs a connection.', style: TextStyle(color: muted, fontSize: 13)),
              ),
          ])
        else
          ref.watch(dayIdeasProvider(tripId)).when(
                loading: () => const LoadingBlock(label: 'Thinking about your days…'),
                error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: () => ref.invalidate(dayIdeasProvider(tripId))),
                data: (result) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final day in result.days)
                    _DayBlock(
                      day: day,
                      currency: result.currency,
                      isAdded: (idea) => _added.contains('${day.day}/${idea.name}'),
                      onAdd: (idea) => _add(idea, day.day),
                    ),
                ]),
              ),
      ]),
    );
  }
}

class _DayBlock extends StatelessWidget {
  const _DayBlock({required this.day, required this.currency, required this.isAdded, required this.onAdd});

  final DayIdeas day;
  final String currency;
  final bool Function(DayIdea idea) isAdded;
  final void Function(DayIdea idea) onAdd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: brandLight, borderRadius: BorderRadius.circular(999)),
            child: Text('Day ${day.day}', style: const TextStyle(color: brandDark, fontWeight: FontWeight.w700, fontSize: 12)),
          ),
          const SizedBox(width: 8),
          if (day.date != null) Text(formatDate(day.date), style: const TextStyle(color: muted, fontSize: 12)),
        ]),
        if (day.theme.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(day.theme, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 8),
        for (final idea in day.items) _IdeaTile(idea: idea, currency: currency, added: isAdded(idea), onAdd: () => onAdd(idea)),
      ]),
    );
  }
}

class _IdeaTile extends StatelessWidget {
  const _IdeaTile({required this.idea, required this.currency, required this.added, required this.onAdd});

  final DayIdea idea;
  final String currency;
  final bool added;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: line), borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(idea.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(
              [
                capitalize(idea.bestTime),
                capitalize(idea.category),
                formatMinutes(idea.durationMin),
                if (idea.estimatedCost > 0) formatMoney(idea.estimatedCost, currency) else 'Free',
              ].join(' · '),
              style: const TextStyle(color: muted, fontSize: 13),
            ),
            if (idea.notes.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(idea.notes, style: const TextStyle(color: muted, fontSize: 12)),
            ],
          ]),
        ),
        const SizedBox(width: 8),
        added
            ? const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(Icons.check_circle, color: brand, semanticLabel: 'Added to the itinerary'),
              )
            : IconButton(
                tooltip: 'Add to the itinerary',
                onPressed: onAdd,
                icon: const Icon(Icons.add_circle_outline, color: brandDark),
              ),
      ]),
    );
  }
}
