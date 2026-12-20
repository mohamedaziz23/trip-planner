import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/db/local_db.dart';
import '../../core/models/trip.dart';
import '../../core/models/trip_docs.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/util/json.dart';
import '../../core/util/object_id.dart';
import '../itinerary/itinerary_logic.dart';

/// What the AI plan added, for the confirmation message.
class PlanResult {
  const PlanResult({required this.places, required this.checklist, required this.hasBudget, this.removed = 0});

  final int places;
  final int checklist;
  final bool hasBudget;

  /// Places deleted because the traveller asked for the itinerary to be replaced.
  final int removed;

  String get message {
    final parts = [
      if (places > 0) '$places place${places == 1 ? '' : 's'}',
      if (hasBudget) 'a planned budget',
      if (checklist > 0) '$checklist checklist item${checklist == 1 ? '' : 's'}',
    ];
    final added = 'AI plan added: ${parts.join(', ')}.';
    return removed > 0
        ? '$added $removed old place${removed == 1 ? ' was' : 's were'} removed. Edit or delete anything you do not like.'
        : '$added Edit or delete anything you do not like.';
  }
}

/// Asks the API for a plan, then saves it through the normal offline-first writes
/// (places, planned budget on the trip, checklist items), so everything stays editable.
///
/// [keywords] is free text from the traveller ("beaches, temples, street food") that the server
/// weighs above the stored preferences. [replace] empties the itinerary first: without it a trip
/// that is already planned gets nothing back, because every place the model knows is already there.
/// The old places are deleted only AFTER the plan arrives, so a failed call costs nothing.
Future<PlanResult> generateAndApplyPlan(WidgetRef ref, Trip trip, {String keywords = '', bool replace = false}) async {
  final sync = ref.read(syncProvider.notifier);
  // the trip must exist on the server before the AI can plan it
  await sync.flushOutbox();
  final Object? data;
  try {
    data = await ref.read(apiClientProvider).post(
          '/trips/${trip.id}/ai/plan',
          body: {'keywords': keywords, 'fresh': replace},
          receiveTimeout: const Duration(seconds: 150),
        );
  } on ApiException catch (e) {
    if (e.status == 404) throw ApiException(404, 'This trip is not on the server yet. Check your connection and try again.');
    rethrow;
  }
  final plan = asMap(data);

  // ---- itinerary: new places go after the ones already on that day
  var existing = ref.read(placesProvider(trip.id)).value ?? const <Place>[];
  var removed = 0;
  if (replace && existing.isNotEmpty) {
    for (final p in existing) {
      await sync.deleteDoc(Entity.places, trip.id, p.id);
      removed++;
    }
    existing = const <Place>[];
  }
  final byDay = groupByDay(existing);
  var places = 0;
  for (final day in asMapList(plan['days'])) {
    final d = integer(day['day']);
    if (d < 1) continue;
    var order = nextOrder(byDay[d]);
    for (final p in asMapList(day['places'])) {
      final payload = <String, dynamic>{
        'name': str(p['name']),
        'lat': dbl(p['lat']),
        'lng': dbl(p['lng']),
        'address': str(p['address']),
        'category': str(p['category'], 'sight'),
        'day': d,
        'startTime': null,
        'durationMin': integer(p['durationMin'], 60),
        'estimatedCost': dbl(p['estimatedCost']),
        'notes': str(p['notes']),
        'order': order++,
      };
      await sync.createDoc(Entity.places, trip.id, {'_id': objectId(), 'trip': trip.id, ...payload}, payload);
      places++;
    }
  }

  // ---- planned budget per category
  final budget = {for (final e in asMap(plan['budgetPlan']).entries) e.key: dbl(e.value)}..removeWhere((_, v) => v <= 0);
  if (budget.isNotEmpty) await sync.updateDoc(Entity.trips, trip.id, trip.id, {'budgetPlan': budget});

  // ---- destination-specific packing items
  var items = 0;
  for (final c in asMapList(plan['checklist'])) {
    final payload = <String, dynamic>{'label': str(c['label']), 'quantity': 1, 'category': str(c['category'], 'other'), 'isPacked': false};
    await sync.createDoc(
      Entity.checklist,
      trip.id,
      {'_id': objectId(), 'trip': trip.id, ...payload, 'source': 'manual', 'templateKey': null, 'isEdited': false},
      payload,
    );
    items++;
  }
  return PlanResult(places: places, checklist: items, hasBudget: budget.isNotEmpty, removed: removed);
}

/// Pop-up that offers the AI plan. Returns the result when a plan was added, null otherwise.
Future<PlanResult?> showAiPlanDialog(BuildContext context, Trip trip) => showDialog<PlanResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AiPlanDialog(trip: trip),
    );

class _AiPlanDialog extends ConsumerStatefulWidget {
  const _AiPlanDialog({required this.trip});

  final Trip trip;

  @override
  ConsumerState<_AiPlanDialog> createState() => _AiPlanDialogState();
}

/// Starting points for the keyword field: one tap is faster than typing, and they show the
/// traveller what kind of words the plan actually reacts to.
const _keywordHints = <String>[
  'beaches and sunsets',
  'temples and culture',
  'street food',
  'hiking and nature',
  'nightlife',
  'museums',
  'off the beaten track',
  'relaxed, few places a day',
];

class _AiPlanDialogState extends ConsumerState<_AiPlanDialog> {
  final _keywords = TextEditingController();
  bool _busy = false;
  bool _replace = false;
  String? _error;

  @override
  void dispose() {
    _keywords.dispose();
    super.dispose();
  }

  /// Places already planned: how many would be thrown away by "replace", and the reason the plan
  /// comes back empty when they are kept.
  int get _existing => (ref.watch(placesProvider(widget.trip.id)).value ?? const <Place>[]).length;

  void _addHint(String hint) {
    final text = _keywords.text.trim();
    if (text.toLowerCase().contains(hint.toLowerCase())) return;
    _keywords.text = text.isEmpty ? hint : '$text, $hint';
    _keywords.selection = TextSelection.collapsed(offset: _keywords.text.length);
    setState(() {});
  }

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await generateAndApplyPlan(ref, widget.trip, keywords: _keywords.text.trim(), replace: _replace);
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final existing = _existing;
    return AlertDialog(
      icon: const CircleAvatar(backgroundColor: brandLight, foregroundColor: brandDark, child: Icon(Icons.auto_awesome)),
      title: Text(_busy ? 'Planning your trip…' : 'Let the AI plan your trip?', textAlign: TextAlign.center),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: _busy
            ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: const [
                Center(child: Padding(padding: EdgeInsets.symmetric(vertical: 12), child: CircularProgressIndicator())),
                Text('Choosing places for each day, splitting your budget and preparing the checklist. This can take up to a minute.', style: TextStyle(color: muted)),
              ])
            : SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Based on ${trip.destination}, your dates, budget and preferences, the AI will add:', style: const TextStyle(color: muted)),
                  const SizedBox(height: 10),
                  _bullet(Icons.map_outlined, 'Places for each day of the itinerary'),
                  _bullet(Icons.account_balance_wallet_outlined, 'A planned budget per category'),
                  _bullet(Icons.checklist, 'Packing items specific to the destination'),
                  const SizedBox(height: 14),
                  const Text('What do you want this trip to be about?', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _keywords,
                    maxLength: 400,
                    minLines: 1,
                    maxLines: 3,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      hintText: 'beaches, temples, street food, no early mornings…',
                      counterText: '',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final hint in _keywordHints)
                      ActionChip(
                        label: Text(hint, style: const TextStyle(fontSize: 12)),
                        onPressed: () => _addHint(hint),
                      ),
                  ]),
                  if (existing > 0) ...[
                    const SizedBox(height: 10),
                    SwitchListTile(
                      value: _replace,
                      onChanged: (v) => setState(() => _replace = v),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Replace the itinerary', style: TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        _replace
                            ? 'The $existing place${existing == 1 ? '' : 's'} already planned will be deleted and the AI will start from scratch.'
                            : 'Keeps the $existing place${existing == 1 ? '' : 's'} already planned and only adds new ones — the AI may find nothing left to add.',
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  const Text('You can edit or delete anything afterwards.', style: TextStyle(fontWeight: FontWeight.w600)),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: const Color(0xFFFEE2E2), borderRadius: BorderRadius.circular(8)),
                      child: Text(_error!, style: const TextStyle(color: danger, fontSize: 13)),
                    ),
                  ],
                ]),
              ),
      ),
      actions: _busy
          ? null
          : [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Not now')),
              FilledButton.icon(
                onPressed: _run,
                icon: Icon(_replace ? Icons.autorenew : Icons.auto_awesome, size: 18),
                label: Text(_replace ? 'Replace and generate' : (_error == null ? 'Generate the plan' : 'Try again')),
              ),
            ],
    );
  }

  Widget _bullet(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [Icon(icon, size: 18, color: brand), const SizedBox(width: 10), Expanded(child: Text(text))]),
      );
}

/// Whether the server has an AI model configured (`GET /ai/status`).
final aiEnabledProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    final data = asMap(await ref.read(apiClientProvider).get('/ai/status', auth: false));
    return boolean(data['enabled']);
  } catch (_) {
    return false;
  }
});

final _offered = <String>{};

/// Invisible helper placed in the trip page: right after a trip was created it shows the pop-up once,
/// when the device is online and the AI is configured.
class PlanOffer extends ConsumerStatefulWidget {
  const PlanOffer({super.key, required this.trip, required this.offer, required this.onApplied});

  final Trip trip;
  final bool offer;
  final VoidCallback onApplied;

  @override
  ConsumerState<PlanOffer> createState() => _PlanOfferState();
}

class _PlanOfferState extends ConsumerState<PlanOffer> {
  @override
  void initState() {
    super.initState();
    if (widget.offer && _offered.add(widget.trip.id)) WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  Future<void> _show() async {
    if (!mounted || !ref.read(onlineProvider)) return;
    final enabled = await ref.read(aiEnabledProvider.future);
    if (!enabled || !mounted) return;
    final result = await showAiPlanDialog(context, widget.trip);
    if (result == null || !mounted) return;
    toast(result.message);
    widget.onApplied();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// "Plan with AI" card of the overview: same flow as the pop-up, available at any time.
class AiPlanCard extends ConsumerWidget {
  const AiPlanCard({super.key, required this.trip, required this.onApplied});

  final Trip trip;
  final VoidCallback onApplied;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(onlineProvider);
    final enabled = ref.watch(aiEnabledProvider).value ?? false;
    final ready = online && enabled;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 10, children: [
          const CircleAvatar(backgroundColor: brandLight, foregroundColor: brandDark, child: Icon(Icons.auto_awesome)),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Plan with AI', style: TextStyle(fontWeight: FontWeight.w700)),
              Text(
                !enabled ? 'The AI is not configured on this server.' : (!online ? 'Needs a connection.' : 'Adds places for each day, a planned budget and packing items for ${trip.destination}.'),
                style: const TextStyle(color: muted, fontSize: 13),
              ),
            ]),
          ),
          FilledButton.icon(
            onPressed: ready
                ? () async {
                    final result = await showAiPlanDialog(context, trip);
                    if (result == null) return;
                    toast(result.message);
                    onApplied();
                  }
                : null,
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('Generate'),
          ),
        ]),
      ),
    );
  }
}
