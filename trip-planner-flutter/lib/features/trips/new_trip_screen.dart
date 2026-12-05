import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/util/json.dart';
import 'trip_assistant.dart';
import 'trip_form.dart';
import 'trip_form_values.dart';

enum _Mode { choose, ai, manual }

/// "New trip": either the AI assistant or the manual form.
class NewTripScreen extends ConsumerStatefulWidget {
  const NewTripScreen({super.key});

  @override
  ConsumerState<NewTripScreen> createState() => _NewTripScreenState();
}

class _NewTripScreenState extends ConsumerState<NewTripScreen> {
  _Mode _mode = _Mode.choose;
  TripFormValues? _prefill;
  bool? _aiEnabled;

  @override
  void initState() {
    super.initState();
    _loadAiStatus();
  }

  Future<void> _loadAiStatus() async {
    try {
      final data = asMap(await ref.read(apiClientProvider).get('/ai/status', auth: false));
      if (mounted) setState(() => _aiEnabled = boolean(data['enabled']));
    } catch (_) {
      if (mounted) setState(() => _aiEnabled = false);
    }
  }

  Future<void> _create(TripFormValues values) async {
    final online = ref.read(onlineProvider);
    final id = await createTripLocally(ref, values);
    toast(online ? 'Trip created — your packing list is being generated' : 'Trip saved offline — it will sync when you reconnect');
    if (mounted) context.go('/trips/$id?plan=1');
  }

  void _back() {
    if (_mode == _Mode.choose) {
      context.pop();
    } else {
      setState(() => _mode = _Mode.choose);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    final user = ref.watch(authProvider).user;
    final title = switch (_mode) {
      _Mode.choose => 'Plan a new trip',
      _Mode.ai => 'Plan with the AI assistant',
      _Mode.manual => 'Plan a new trip',
    };

    Widget body;
    switch (_mode) {
      case _Mode.ai:
        body = TripAssistant(
          onCreate: _create,
          onEdit: (values) => setState(() {
            _prefill = values;
            _mode = _Mode.manual;
          }),
        );
      case _Mode.manual:
        body = SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(_prefill != null ? 'Review what the assistant understood, then create the trip.' : 'You can change everything later.', style: const TextStyle(color: muted)),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: TripForm(initial: _prefill, defaultCurrency: user?.baseCurrency, submitLabel: 'Create trip', onSubmit: _create),
                  ),
                ),
              ]),
            ),
          ),
        );
      case _Mode.choose:
        final aiNote = !online ? 'Needs a connection' : (_aiEnabled == false ? 'Not configured on this server' : null);
        body = ListView(padding: const EdgeInsets.all(16), children: [
          const Text('How would you like to start?', style: TextStyle(color: muted)),
          const SizedBox(height: 12),
          _ChoiceCard(
            icon: Icons.auto_awesome,
            title: 'With the AI assistant',
            text: 'Tell me about your trip in your own words. I ask for what is missing, then you confirm.',
            note: aiNote,
            enabled: online && _aiEnabled == true,
            onTap: () => setState(() => _mode = _Mode.ai),
          ),
          const SizedBox(height: 12),
          _ChoiceCard(
            icon: Icons.edit_outlined,
            title: 'Manually',
            text: 'Fill in the form yourself: destination, dates, budget and preferences.',
            enabled: true,
            onTap: () => setState(() {
              _prefill = null;
              _mode = _Mode.manual;
            }),
          ),
        ]);
    }

    // Browser layout: no app bar (the site header is above); page title with a back arrow, narrow column.
    final web = isWebLayout(context);
    return PopScope(
      canPop: _mode == _Mode.choose,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: web
          ? PageContainer(
              maxWidth: 768,
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                WebPageHeader(
                  title: title,
                  leading: IconButton(tooltip: 'Back', onPressed: _back, icon: const Icon(Icons.arrow_back)),
                ),
                Expanded(child: body),
              ]),
            )
          : Scaffold(
        appBar: AppBar(title: Text(title), leading: BackButton(onPressed: _back)),
        body: SafeArea(child: body),
      ),
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({required this.icon, required this.title, required this.text, this.note, required this.enabled, required this.onTap});

  final IconData icon;
  final String title;
  final String text;
  final String? note;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: enabled ? 1 : 0.6,
        child: Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: enabled ? onTap : null,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(backgroundColor: brandLight, foregroundColor: brandDark, child: Icon(icon)),
                const SizedBox(height: 12),
                Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(text, style: const TextStyle(color: muted)),
                if (note != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(note!, style: const TextStyle(color: warning, fontSize: 12, fontWeight: FontWeight.w600))),
              ]),
            ),
          ),
        ),
      );
}
