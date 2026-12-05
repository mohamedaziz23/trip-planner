import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/models/trip.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/file_saver.dart';
import '../../core/util/json.dart';
import '../itinerary/web_tab_body.dart';
import 'journal_ai_logic.dart';

// AI features of the journal (online only): trip story (streamed), story book export (PDF / PPTX)
// and the "Improve with AI" proposal of the entry form.
// Port of `StoryModal` and `enhance()` in `trip-planner-web/src/app/trips/[id]/journal/page.tsx`.

/// Whether the server has an AI model configured (`GET /ai/status`). Re-checked when the connection returns.
final journalAiEnabledProvider = FutureProvider.autoDispose<bool>((ref) async {
  ref.watch(onlineProvider);
  try {
    final data = asMap(await ref.read(apiClientProvider).get('/ai/status', auth: false));
    return boolean(data['enabled']);
  } catch (_) {
    return false;
  }
});

/// Why the AI actions cannot be used right now (null = they can), from the connection and `/ai/status`.
final journalAiHintProvider = Provider.autoDispose<String?>((ref) {
  final online = ref.watch(onlineProvider);
  final enabled = ref.watch(journalAiEnabledProvider).value;
  return aiUnavailableHint(online: online, aiEnabled: enabled);
});

// ------------------------------------------------------------------ actions of the journal tab

/// "Tell the story of my trip" + "Export story book". Inline buttons in the browser header; a card above the
/// entries on mobile.
class JournalAiActions extends ConsumerWidget {
  const JournalAiActions({super.key, required this.trip, required this.hasEntries});

  final Trip trip;
  final bool hasEntries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aiHint = ref.watch(journalAiHintProvider);
    final hint = aiHint ?? (hasEntries ? null : 'Write a journal entry first');
    final enabled = hint == null;

    if (isWebLayout(context)) {
      final buttons = Row(mainAxisSize: MainAxisSize.min, children: [
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: webSmallButton, padding: const EdgeInsets.symmetric(horizontal: 14)),
            onPressed: enabled ? () => showStory(context, trip) : null,
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('Tell the story of my trip'),
          ),
          const SizedBox(width: 8),
          BookExportMenu(trip: trip, enabled: enabled, compact: true),
      ]);
      return hint == null ? buttons : Tooltip(message: hint, child: buttons);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.auto_awesome, color: brand, size: 20),
            const SizedBox(width: 8),
            Text('Your trip story', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 4),
          const Text('Let the AI weave your entries into one story, or a book to keep.', style: TextStyle(color: muted, fontSize: 13)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: enabled ? () => showStory(context, trip) : null,
              icon: const Icon(Icons.auto_awesome, size: 18),
              label: const Text('Tell the story of my trip'),
            ),
            BookExportMenu(trip: trip, enabled: enabled),
          ]),
          if (hint != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(hint, style: const TextStyle(color: muted, fontSize: 12))),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------------ story book export

/// Button with a PDF / PowerPoint choice that downloads `GET /trips/:id/journal/book` and opens the file.
class BookExportMenu extends ConsumerStatefulWidget {
  const BookExportMenu({super.key, required this.trip, this.enabled = true, this.compact = false});

  final Trip trip;
  final bool enabled;

  /// Browser header size.
  final bool compact;

  @override
  ConsumerState<BookExportMenu> createState() => _BookExportMenuState();
}

class _BookExportMenuState extends ConsumerState<BookExportMenu> {
  BookFormat? _exporting;

  Future<void> _export(BookFormat format) async {
    if (_exporting != null) return;
    setState(() => _exporting = format);
    Uint8List? bytes;
    try {
      bytes = await ref.read(apiClientProvider).download(bookPath(widget.trip.id, format), receiveTimeout: const Duration(minutes: 3));
    } catch (e) {
      toast(errorMessage(e), error: true);
    }
    try {
      if (bytes != null) {
        await saveAndOpenBytes(bytes, bookFileName(widget.trip.title, format), mimeType: format.mimeType);
        toast('Story book ready');
      }
    } catch (e) {
      toast('The file could not be opened: ${e is ApiException ? e.message : e}', error: true);
    } finally {
      if (mounted) setState(() => _exporting = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    final busy = _exporting != null;
    final canUse = widget.enabled && online && !busy;
    final icon = busy
        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
        : const Icon(Icons.menu_book_outlined, size: 18);
    final label = Text(busy ? 'Preparing ${_exporting!.extension.toUpperCase()}...' : 'Export story book');
    final style = widget.compact ? OutlinedButton.styleFrom(minimumSize: webSmallButton, padding: const EdgeInsets.symmetric(horizontal: 14)) : null;
    return MenuAnchor(
      menuChildren: [
        for (final f in BookFormat.values)
          MenuItemButton(
            leadingIcon: Icon(f == BookFormat.pdf ? Icons.picture_as_pdf_outlined : Icons.slideshow_outlined, size: 18),
            onPressed: () => _export(f),
            child: Text(f.label),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton.icon(
        style: style,
        onPressed: canUse ? () => controller.isOpen ? controller.close() : controller.open() : null,
        icon: icon,
        label: label,
      ),
    );
  }
}

// ------------------------------------------------------------------ story

/// Opens the story view: a centered dialog in the browser, a full-screen page on mobile.
Future<void> showStory(BuildContext context, Trip trip) {
  if (isWebLayout(context)) {
    return showDialog<void>(context: context, builder: (_) => StoryView(trip: trip, web: true));
  }
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StoryView(trip: trip, web: false)));
}

/// Streams `POST /trips/:id/journal/story` and shows the text as it arrives, with copy / regenerate / export.
class StoryView extends ConsumerStatefulWidget {
  const StoryView({super.key, required this.trip, required this.web});

  final Trip trip;
  final bool web;

  @override
  ConsumerState<StoryView> createState() => _StoryViewState();
}

class _StoryViewState extends ConsumerState<StoryView> {
  StreamSubscription<StoryState>? _sub;
  StoryState _state = const StoryState.loading();

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _start() {
    _sub?.cancel();
    setState(() => _state = const StoryState.loading());
    final chunks = ref.read(apiClientProvider).streamText('POST', '/trips/${widget.trip.id}/journal/story');
    _sub = storyStates(chunks).listen((s) {
      if (mounted) setState(() => _state = s);
    });
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _state.text.trim()));
    toast('Story copied');
  }

  Widget _text() {
    final s = _state;
    if (s.status == StoryStatus.loading) return const LoadingBlock(label: 'Writing your story...');
    if (s.status == StoryStatus.error && !s.hasText) {
      return Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 16),
        const Icon(Icons.error_outline, size: 40, color: danger),
        const SizedBox(height: 10),
        Text(s.error ?? 'Something went wrong', textAlign: TextAlign.center, style: const TextStyle(color: danger)),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SelectableText(
        s.status == StoryStatus.streaming ? '${s.text.trimLeft()} ▍' : s.text.trim(),
        style: const TextStyle(height: 1.55, fontSize: 15, color: ink),
      ),
      if (s.status == StoryStatus.error) ...[
        const SizedBox(height: 12),
        Text('${s.error ?? 'The story was interrupted'} The text above may be incomplete.', style: const TextStyle(color: danger, fontSize: 13)),
      ],
    ]);
  }

  Widget _actions() {
    final hint = ref.watch(journalAiHintProvider);
    final regenerate = OutlinedButton.icon(
      onPressed: (_state.busy || hint != null) ? null : _start,
      icon: const Icon(Icons.refresh, size: 18),
      label: const Text('Regenerate'),
    );
    final copy = OutlinedButton.icon(
      onPressed: _state.hasText ? _copy : null,
      icon: const Icon(Icons.copy_outlined, size: 18),
      label: const Text('Copy'),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 8, runSpacing: 8, alignment: widget.web ? WrapAlignment.end : WrapAlignment.start, children: [
        BookExportMenu(trip: widget.trip, enabled: hint == null),
        copy,
        regenerate,
        if (widget.web) TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      ]),
      if (hint != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(hint, textAlign: widget.web ? TextAlign.end : TextAlign.start, style: const TextStyle(color: muted, fontSize: 12))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.web) {
      return Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 672, maxHeight: MediaQuery.sizeOf(context).height * 0.9),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 4),
              child: Row(children: [
                Expanded(child: Text('Your trip story', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
                IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
              ]),
            ),
            const Divider(height: 1),
            Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 20), child: _text())),
            const Divider(height: 1),
            Padding(padding: const EdgeInsets.all(16), child: _actions()),
          ]),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Your trip story')),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), child: _text()),
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(padding: const EdgeInsets.all(12), child: _actions()),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------------ enhance proposal

/// Shows what "Improve with AI" proposes; resolves to true when the user accepts it, false / null otherwise.
Future<bool?> showEnhanceProposal(
  BuildContext context, {
  required EnhanceResult result,
  required String currentTitle,
  required String currentBody,
  required String currentMood,
}) {
  return showFormSheet<bool>(
    context,
    title: 'Improve with AI',
    builder: (ctx) => _EnhanceProposal(result: result, currentTitle: currentTitle, currentBody: currentBody, currentMood: currentMood),
  );
}

class _EnhanceProposal extends StatelessWidget {
  const _EnhanceProposal({required this.result, required this.currentTitle, required this.currentBody, required this.currentMood});

  final EnhanceResult result;
  final String currentTitle;
  final String currentBody;
  final String currentMood;

  @override
  Widget build(BuildContext context) {
    final changed = result.differsFrom(title: currentTitle, body: currentBody, mood: currentMood);
    if (!changed) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('The AI found nothing to improve - your entry already reads well.', style: TextStyle(color: muted)),
        const SizedBox(height: 16),
        Align(alignment: Alignment.centerRight, child: FilledButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Close'))),
      ]);
    }
    final titleChanged = result.title != currentTitle.trim();
    final bodyChanged = result.body != currentBody.trim();
    final mood = result.mood != null && result.mood != currentMood ? result.mood : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Here is a polished version. Use it to fill the form, or discard it and keep your own words.', style: TextStyle(color: muted, fontSize: 13)),
      if (titleChanged) ...[
        const SizedBox(height: 14),
        const _Label('Title'),
        _Panel(child: Text(result.title.isEmpty ? '(no title)' : result.title, style: const TextStyle(fontWeight: FontWeight.w600))),
      ],
      if (bodyChanged) ...[
        const SizedBox(height: 14),
        const _Label('Your day'),
        _Panel(child: Text(result.body, style: const TextStyle(height: 1.45))),
      ],
      if (mood != null) ...[
        const SizedBox(height: 14),
        const _Label('Suggested mood'),
        _Panel(child: Text('${moodEmoji(mood)} ${moods.firstWhere((m) => m.value == mood).label}', style: const TextStyle(fontWeight: FontWeight.w600))),
      ],
      const SizedBox(height: 18),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Discard')),
        const SizedBox(width: 8),
        FilledButton.icon(onPressed: () => Navigator.of(context).pop(true), icon: const Icon(Icons.check, size: 18), label: const Text('Use this version')),
      ]),
    ]);
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
      );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: brandLight.withValues(alpha: 0.35), border: Border.all(color: line), borderRadius: BorderRadius.circular(10)),
        child: child,
      );
}
