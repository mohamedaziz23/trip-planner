import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import '../../core/util/object_id.dart';
import 'itinerary_logic.dart';

/// Talking to the itinerary: "move the castle to day 3", "add a cheap dinner on day 2".
///
/// The server only ever PROPOSES. Every change is shown as a list the traveller confirms, and
/// applying it goes through the ordinary offline-first writes, so a misread sentence cannot
/// quietly rewrite a trip other people share, and the work still queues when offline.

// ----------------------------------------------------------------- one proposed change
class ChatAction {
  const ChatAction({
    required this.type,
    this.placeId = '',
    this.placeName = '',
    this.day,
    this.startTime,
    this.durationMin,
    this.name = '',
    this.category = 'sight',
    this.address = '',
    this.lat = 0,
    this.lng = 0,
    this.estimatedCost = 0,
    this.notes = '',
  });

  /// add | move | retime | remove
  final String type;
  final String placeId;
  final String placeName;
  final int? day;
  final String? startTime;
  final int? durationMin;
  final String name;
  final String category;
  final String address;
  final double lat;
  final double lng;
  final double estimatedCost;
  final String notes;

  /// What the traveller reads before confirming.
  String get label => switch (type) {
        'add' => 'Add $name${day == null ? '' : ' to day $day'}',
        'move' => day == null ? 'Take $placeName off its day' : 'Move $placeName to day $day',
        'retime' => [
            'Change $placeName:',
            if (startTime != null) 'start at $startTime',
            if (durationMin != null) 'last ${formatMinutes(durationMin!)}',
          ].join(' '),
        'remove' => 'Remove $placeName',
        _ => type,
      };

  IconData get icon => switch (type) {
        'add' => Icons.add_location_alt_outlined,
        'move' => Icons.swap_horiz,
        'retime' => Icons.schedule,
        'remove' => Icons.delete_outline,
        _ => Icons.edit_outlined,
      };

  factory ChatAction.fromJson(Map<String, dynamic> j) => ChatAction(
        type: str(j['type']),
        placeId: str(j['placeId']),
        placeName: str(j['placeName']),
        day: integerOrNull(j['day']),
        startTime: strOrNull(j['startTime']),
        durationMin: integerOrNull(j['durationMin']),
        name: str(j['name']),
        category: str(j['category'], 'sight'),
        address: str(j['address']),
        lat: dbl(j['lat']),
        lng: dbl(j['lng']),
        estimatedCost: dbl(j['estimatedCost']),
        notes: str(j['notes']),
      );
}

class ChatTurn {
  ChatTurn({required this.role, required this.text, this.actions = const [], this.applied = false});

  /// user | assistant
  final String role;
  final String text;
  final List<ChatAction> actions;

  /// Set once the traveller has confirmed this turn's changes.
  bool applied;
}

/// Applies confirmed changes through the usual offline-first writes.
/// Returns how many went through.
Future<int> applyChatActions(WidgetRef ref, Trip trip, List<ChatAction> actions) async {
  final sync = ref.read(syncProvider.notifier);
  var done = 0;
  for (final a in actions) {
    switch (a.type) {
      case 'add':
        final existing = ref.read(placesProvider(trip.id)).value ?? const <Place>[];
        final payload = <String, dynamic>{
          'name': a.name,
          'lat': a.lat,
          'lng': a.lng,
          'address': a.address,
          'category': a.category,
          'day': a.day,
          'startTime': null,
          'durationMin': a.durationMin ?? 60,
          'estimatedCost': a.estimatedCost,
          'notes': a.notes,
          'order': nextOrder(groupByDay(existing)[a.day]),
        };
        await sync.createDoc(Entity.places, trip.id, {'_id': objectId(), 'trip': trip.id, ...payload}, payload);
      case 'move':
        final existing = ref.read(placesProvider(trip.id)).value ?? const <Place>[];
        await sync.updateDoc(Entity.places, trip.id, a.placeId, {'day': a.day, 'order': nextOrder(groupByDay(existing)[a.day])});
      case 'retime':
        await sync.updateDoc(Entity.places, trip.id, a.placeId, {
          if (a.startTime != null) 'startTime': a.startTime,
          if (a.durationMin != null) 'durationMin': a.durationMin,
        });
      case 'remove':
        await sync.deleteDoc(Entity.places, trip.id, a.placeId);
      default:
        continue;
    }
    done++;
  }
  return done;
}

/// Opens the chat: a bottom sheet on mobile, a centred dialog in a browser.
Future<void> showItineraryChat(BuildContext context, Trip trip) {
  if (isWebLayout(context)) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
          child: _ItineraryChat(trip: trip),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => FractionallySizedBox(heightFactor: 0.92, child: _ItineraryChat(trip: trip)),
  );
}

class _ItineraryChat extends ConsumerStatefulWidget {
  const _ItineraryChat({required this.trip});

  final Trip trip;

  @override
  ConsumerState<_ItineraryChat> createState() => _ItineraryChatState();
}

class _ItineraryChatState extends ConsumerState<_ItineraryChat> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<ChatTurn> _turns = [];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        }
      });

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _turns.add(ChatTurn(role: 'user', text: text));
      _input.clear();
      _busy = true;
      _error = null;
    });
    _toBottom();
    try {
      final data = await ref.read(apiClientProvider).post(
            '/trips/${widget.trip.id}/ai/itinerary-chat',
            body: {
              'messages': [
                for (final t in _turns.where((t) => t.text.isNotEmpty)) {'role': t.role, 'content': t.text},
              ],
            },
            receiveTimeout: const Duration(seconds: 60),
          );
      final map = asMap(data);
      if (!mounted) return;
      setState(() {
        _turns.add(ChatTurn(
          role: 'assistant',
          text: str(map['reply']),
          actions: asMapList(map['actions']).map(ChatAction.fromJson).toList(),
        ));
        _busy = false;
      });
      _toBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = errorMessage(e);
      });
    }
  }

  Future<void> _apply(ChatTurn turn) async {
    try {
      final n = await applyChatActions(ref, widget.trip, turn.actions);
      if (!mounted) return;
      setState(() => turn.applied = true);
      toast('$n change${n == 1 ? '' : 's'} applied to the itinerary');
    } catch (e) {
      toast(errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
        child: Row(children: [
          const CircleAvatar(backgroundColor: brandLight, foregroundColor: brandDark, radius: 16, child: Icon(Icons.auto_awesome, size: 17)),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Change the itinerary', style: TextStyle(fontWeight: FontWeight.w700)),
              Text('Ask in your own words; nothing changes until you confirm.', style: TextStyle(color: muted, fontSize: 12)),
            ]),
          ),
          IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
        ]),
      ),
      const Divider(height: 1),
      Expanded(
        child: _turns.isEmpty
            ? const _Hints()
            : ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(16),
                itemCount: _turns.length,
                itemBuilder: (_, i) => _TurnBubble(turn: _turns[i], onApply: () => _apply(_turns[i])),
              ),
      ),
      if (_busy) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator()),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(_error!, style: const TextStyle(color: danger, fontSize: 13)),
        ),
      const Divider(height: 1),
      Padding(
        padding: EdgeInsets.fromLTRB(12, 10, 12, MediaQuery.viewInsetsOf(context).bottom + 12),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: _input,
              enabled: online && !_busy,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              decoration: InputDecoration(
                hintText: online ? 'Move the castle to day 3…' : 'Needs a connection',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(onPressed: online && !_busy ? _send : null, child: const Icon(Icons.send, size: 18)),
        ]),
      ),
    ]);
  }
}

class _Hints extends StatelessWidget {
  const _Hints();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Try asking', style: TextStyle(fontWeight: FontWeight.w700)),
          SizedBox(height: 10),
          Text('• Move the castle to day 3', style: TextStyle(color: muted)),
          Text('• Add a cheap seafood dinner on day 2', style: TextStyle(color: muted)),
          Text('• Make the museum start at 10:00', style: TextStyle(color: muted)),
          Text('• Remove the shopping street', style: TextStyle(color: muted)),
          Text('• What is planned on day 1?', style: TextStyle(color: muted)),
          SizedBox(height: 16),
          Text(
            'Every change is shown for you to confirm first, and is saved like any other edit — including offline.',
            style: TextStyle(color: muted, fontSize: 12),
          ),
        ]),
      );
}

class _TurnBubble extends StatelessWidget {
  const _TurnBubble({required this.turn, required this.onApply});

  final ChatTurn turn;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final isUser = turn.role == 'user';
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxWidth: 420),
        decoration: BoxDecoration(
          color: isUser ? brandLight : Colors.white,
          border: Border.all(color: isUser ? brandLight : line),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (turn.text.isNotEmpty) Text(turn.text, style: TextStyle(color: isUser ? brandDark : ink)),
          if (turn.actions.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final a in turn.actions)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(a.icon, size: 16, color: a.type == 'remove' ? danger : brandDark),
                  const SizedBox(width: 8),
                  Expanded(child: Text(a.label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                ]),
              ),
            const SizedBox(height: 4),
            if (turn.applied)
              const Row(children: [
                Icon(Icons.check_circle, size: 16, color: brand),
                SizedBox(width: 6),
                Text('Applied to the itinerary', style: TextStyle(color: brand, fontSize: 12, fontWeight: FontWeight.w600)),
              ])
            else
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: onApply,
                  icon: const Icon(Icons.check, size: 16),
                  label: Text('Apply ${turn.actions.length} change${turn.actions.length == 1 ? '' : 's'}'),
                ),
              ),
          ],
        ]),
      ),
    );
  }
}
