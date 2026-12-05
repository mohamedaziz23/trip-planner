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
  const PlanResult({required this.places, required this.checklist, required this.hasBudget});

  final int places;
  final int checklist;
  final bool hasBudget;

  String get message {
    final parts = [
      if (places > 0) '$places place${places == 1 ? '' : 's'}',
      if (hasBudget) 'a planned budget',
      if (checklist > 0) '$checklist checklist item${checklist == 1 ? '' : 's'}',
    ];
    return 'AI plan added: ${parts.join(', ')}. Edit or delete anything you do not like.';
  }
}

/// Asks the API for a plan, then saves it through the normal offline-first writes
/// (places, planned budget on the trip, checklist items), so everything stays editable.
Future<PlanResult> generateAndApplyPlan(WidgetRef ref, Trip trip) async {
  final sync = ref.read(syncProvider.notifier);
  // the trip must exist on the server before the AI can plan it
  await sync.flushOutbox();
  final Object? data;
  try {
    data = await ref.read(apiClientProvider).post('/trips/${trip.id}/ai/plan', receiveTimeout: const Duration(seconds: 150));
  } on ApiException catch (e) {
    if (e.status == 404) throw ApiException(404, 'This trip is not on the server yet. Check your connection and try again.');
    rethrow;
  }
  final plan = asMap(data);

  // ---- itinerary: new places go after the ones already on that day
  final existing = ref.read(placesProvider(trip.id)).value ?? const <Place>[];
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
  return PlanResult(places: places, checklist: items, hasBudget: budget.isNotEmpty);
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

class _AiPlanDialogState extends ConsumerState<_AiPlanDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _run() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await generateAndApplyPlan(ref, widget.trip);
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
    return AlertDialog(
      icon: const CircleAvatar(backgroundColor: brandLight, foregroundColor: brandDark, child: Icon(Icons.auto_awesome)),
      title: Text(_busy ? 'Planning your trip…' : 'Let the AI plan your trip?', textAlign: TextAlign.center),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_busy) ...[
            const Center(child: Padding(padding: EdgeInsets.symmetric(vertical: 12), child: CircularProgressIndicator())),
            const Text('Choosing places for each day, splitting your budget and preparing the checklist. This can take up to a minute.', style: TextStyle(color: muted)),
          ] else ...[
            Text('Based on ${trip.destination}, your dates, budget and preferences, the AI will add:', style: const TextStyle(color: muted)),
            const SizedBox(height: 10),
            _bullet(Icons.map_outlined, 'Places for each day of the itinerary'),
            _bullet(Icons.account_balance_wallet_outlined, 'A planned budget per category'),
            _bullet(Icons.checklist, 'Packing items specific to the destination'),
            const SizedBox(height: 10),
            const Text('You can edit or delete anything afterwards.', style: TextStyle(fontWeight: FontWeight.w600)),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0xFFFEE2E2), borderRadius: BorderRadius.circular(8)),
                child: Text(_error!, style: const TextStyle(color: danger, fontSize: 13)),
              ),
            ],
          ],
        ]),
      ),
      actions: _busy
          ? null
          : [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Not now')),
              FilledButton.icon(onPressed: _run, icon: const Icon(Icons.auto_awesome, size: 18), label: Text(_error == null ? 'Generate the plan' : 'Try again')),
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
