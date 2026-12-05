import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/api/api_exception.dart';
import '../../core/ui/theme.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import 'trip_form.dart';
import 'trip_form_values.dart';

class _ChatMessage {
  const _ChatMessage(this.role, this.content);
  final String role; // user | assistant
  final String content;
}

const _greeting = 'Where is your trip? Tell me where you are going and what you have in mind.';

/// Conversation that fills the trip form. The assistant asks only for what is missing and finally shows
/// a summary: nothing is created until the user presses "Create trip".
class TripAssistant extends ConsumerStatefulWidget {
  const TripAssistant({super.key, required this.onCreate, required this.onEdit});

  final Future<void> Function(TripFormValues values) onCreate;
  final void Function(TripFormValues values) onEdit;

  @override
  ConsumerState<TripAssistant> createState() => _TripAssistantState();
}

class _TripAssistantState extends ConsumerState<TripAssistant> {
  final List<_ChatMessage> _messages = [const _ChatMessage('assistant', _greeting)];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  Map<String, dynamic> _draft = {};
  TripFormValues? _trip;
  List<String> _quick = [];
  bool _thinking = false;
  bool _creating = false;
  String? _error;

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
  }

  Future<void> _send(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || _thinking) return;
    final before = List<_ChatMessage>.from(_messages);
    setState(() {
      _messages.add(_ChatMessage('user', text));
      _input.clear();
      _quick = [];
      _error = null;
      _thinking = true;
    });
    _scrollToEnd();
    try {
      final recent = _messages.length > 30 ? _messages.sublist(_messages.length - 30) : _messages;
      final res = asMap(await ref.read(apiClientProvider).post('/ai/trip-assistant', body: {
        'messages': [for (final m in recent) {'role': m.role, 'content': m.content}],
        'draft': _draft,
      }));
      if (!mounted) return;
      setState(() {
        _messages.add(_ChatMessage('assistant', str(res['reply'])));
        _draft = asMap(res['draft']);
        _trip = res['trip'] is Map ? TripFormValues.fromAssistant(asMap(res['trip'])) : null;
        _quick = strList(res['quickReplies']);
      });
    } catch (err) {
      if (!mounted) return;
      // keep the message in the box so the user can send it again
      setState(() {
        _messages
          ..clear()
          ..addAll(before);
        _input.text = text;
        _error = errorMessage(err);
      });
    } finally {
      if (mounted) setState(() => _thinking = false);
      _scrollToEnd();
    }
  }

  Future<void> _create() async {
    final trip = _trip;
    if (trip == null) return;
    setState(() => _creating = true);
    try {
      await widget.onCreate(trip);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    return Column(children: [
      Expanded(
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          children: [
            for (final m in _messages) _Bubble(m),
            if (_thinking) const _Bubble(_ChatMessage('assistant', 'Thinking…'), dim: true),
            if (_trip != null) ...[const SizedBox(height: 8), _SummaryCard(trip: _trip!, creating: _creating, online: online, onCreate: _create, onEdit: () => widget.onEdit(_trip!))],
            if (_quick.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 8, runSpacing: 8, children: [for (final q in _quick) ActionChip(label: Text(q, style: const TextStyle(color: ink, fontSize: 13)), backgroundColor: Colors.white, onPressed: () => _send(q))]),
              ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: _InlineError(_error!)),
            if (!online) const Padding(padding: EdgeInsets.only(top: 8), child: _InlineError('The assistant needs a connection. You can still fill the form manually.')),
          ],
        ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _input,
                enabled: online && !_thinking,
                maxLength: 1000,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: _send,
                decoration: InputDecoration(hintText: _trip != null ? 'Anything to change?' : 'Type your answer…', counterText: ''),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: 'Send',
              onPressed: online && !_thinking ? () => _send(_input.text) : null,
              icon: _thinking ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(10)),
        child: Text(message, style: const TextStyle(color: Color(0xFF78350F), fontSize: 13)),
      );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.message, {this.dim = false});

  final _ChatMessage message;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final mine = message.role == 'user';
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
        decoration: BoxDecoration(
          color: mine ? brand : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text.rich(TextSpan(children: [
          if (!mine) const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.auto_awesome, size: 16, color: brand))),
          TextSpan(text: message.content, style: TextStyle(color: mine ? Colors.white : (dim ? muted : ink))),
        ])),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.trip, required this.creating, required this.online, required this.onCreate, required this.onEdit});

  final TripFormValues trip;
  final bool creating;
  final bool online;
  final VoidCallback onCreate;
  final VoidCallback onEdit;

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 100, child: Text(label, style: const TextStyle(color: muted, fontSize: 13))),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final p = trip.preferences;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: brand, width: 1.4)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.check_circle, color: brand),
            SizedBox(width: 8),
            Text('Your trip is ready to review', style: TextStyle(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 10),
          _row('Title', trip.title),
          _row('Destination', '${trip.destination}, ${countryName(trip.country)}'),
          _row('Dates', '${formatDate(trip.startDate)} – ${formatDate(trip.endDate)} · ${tripDays(trip.startDate, trip.endDate)} days'),
          _row('Budget', trip.budget > 0 ? formatMoney(trip.budget, trip.baseCurrency) : 'No budget (${trip.baseCurrency})'),
          _row('Type', capitalize(p.tripType)),
          _row('Travellers', travellersLabel(p)),
          _row('Stay', capitalize(p.accommodation)),
          _row('Transport', capitalize(p.transport)),
          if (p.activities.isNotEmpty) _row('Activities', p.activities.map(capitalize).join(', ')),
          if (p.specialNeeds.isNotEmpty) _row('Special needs', p.specialNeeds.map(capitalize).join(', ')),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: creating ? null : onCreate,
              icon: creating ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
              label: const Text('Create trip'),
            ),
            OutlinedButton.icon(onPressed: onEdit, icon: const Icon(Icons.edit_outlined), label: const Text('Edit in the form')),
          ]),
          const SizedBox(height: 8),
          const Text('Something is wrong? Just tell me below and I will update it.', style: TextStyle(color: muted, fontSize: 12)),
        ]),
      ),
    );
  }
}

/// Used by tests and callers that need to know whether an error means "assistant not configured".
bool isAssistantUnavailable(Object err) => err is ApiException && err.status == 503;
