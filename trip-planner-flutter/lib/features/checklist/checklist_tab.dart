import 'dart:async';

import 'package:flutter/services.dart' show FilteringTextInputFormatter;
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
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import '../../core/util/object_id.dart';
import '../itinerary/web_tab_body.dart';
import 'checklist_logic.dart';

/// Packing checklist of a trip. Port of `trip-planner-web/src/app/trips/[id]/checklist/page.tsx`.
class ChecklistTab extends ConsumerStatefulWidget {
  const ChecklistTab({super.key, required this.trip});

  final Trip trip;

  @override
  ConsumerState<ChecklistTab> createState() => _ChecklistTabState();
}

class _ChecklistTabState extends ConsumerState<ChecklistTab> {
  ChecklistFilter _filter = ChecklistFilter.all;
  bool _regenerating = false;
  Map<String, dynamic>? _context;

  Trip get trip => widget.trip;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadContext);
  }

  @override
  void didUpdateWidget(covariant ChecklistTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trip.updatedAt != trip.updatedAt || oldWidget.trip.id != trip.id) Future.microtask(_loadContext);
  }

  /// Season / duration / abroad the server used to generate the list (needs a connection).
  Future<void> _loadContext() async {
    if (!mounted || !ref.read(onlineProvider)) return;
    try {
      final data = asMap(await ref.read(apiClientProvider).get('/trips/${trip.id}/checklist'));
      final ctx = asMap(data['context']);
      if (mounted && ctx.isNotEmpty) setState(() => _context = ctx);
    } catch (_) {
      // optional information
    }
  }

  SyncEngine get _sync => ref.read(syncProvider.notifier);

  Future<void> _toggle(ChecklistItem item, bool packed) async {
    try {
      await _sync.updateDoc(Entity.checklist, trip.id, item.id, {'isPacked': packed});
    } catch (e) {
      toast(errorMessage(e), error: true);
    }
  }

  Future<void> _delete(ChecklistItem item) async {
    final ok = await confirmDialog(context, title: 'Delete item', message: 'Delete "${item.label}"?', confirmLabel: 'Delete', destructive: true);
    if (!ok) return;
    try {
      await _sync.deleteDoc(Entity.checklist, trip.id, item.id);
    } catch (e) {
      toast(errorMessage(e), error: true);
    }
  }

  Future<void> _addItem(String label, int quantity, String category) {
    final payload = <String, dynamic>{'label': label, 'quantity': quantity, 'category': category, 'isPacked': false};
    return _sync.createDoc(
      Entity.checklist,
      trip.id,
      {'_id': objectId(), 'trip': trip.id, ...payload, 'source': 'manual', 'templateKey': null, 'isEdited': false},
      payload,
    );
  }

  Future<void> _openForm({ChecklistItem? item}) => showFormSheet<void>(
        context,
        title: item == null ? 'Add an item' : 'Edit item',
        builder: (_) => _ItemForm(
          item: item,
          onSave: (label, quantity, category) async {
            if (item == null) {
              await _addItem(label, quantity, category);
            } else {
              await _sync.updateDoc(
                Entity.checklist,
                trip.id,
                item.id,
                {'label': label, 'quantity': quantity, 'category': category},
                localExtra: item.source == 'generated' ? {'isEdited': true} : const {},
              );
            }
          },
        ),
      );

  Future<void> _regenerate() async {
    setState(() => _regenerating = true);
    try {
      await _sync.flushOutbox();
      final res = await ref.read(apiClientProvider).request('POST', '/trips/${trip.id}/checklist/generate');
      await _sync.pullTrip(trip.id);
      toast(res.message.isEmpty ? 'Checklist regenerated' : res.message);
      unawaited(_loadContext());
    } catch (e) {
      toast(errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _regenerating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(onlineProvider, (prev, online) {
      if (online && prev == false) _loadContext();
    });
    final items = ref.watch(checklistProvider(trip.id));

    if (isWebLayout(context)) {
      return items.when(
        loading: () => const LoadingBlock(),
        error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: () => ref.invalidate(checklistProvider(trip.id))),
        data: _webContent,
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openForm,
        icon: const Icon(Icons.add),
        label: const Text('Add item'),
      ),
      body: items.when(
        loading: () => const LoadingBlock(),
        error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: () => ref.invalidate(checklistProvider(trip.id))),
        data: _content,
      ),
    );
  }

  /// PWA layout: progress header, inline add form, filter chips, category cards in 2 columns.
  Widget _webContent(List<ChecklistItem> items) {
    final online = ref.watch(onlineProvider);
    final progress = checklistProgress(items);
    final groups = groupChecklist(items, _filter);

    Widget card(ChecklistGroup g) => _CategoryCard(group: g, onToggle: _toggle, onEdit: (i) => _openForm(item: i), onDelete: _delete);

    return WebTabBody(
      children: [
        _HeaderCard(
          progress: progress,
          trip: trip,
          context: _context,
          online: online,
          regenerating: _regenerating,
          onRegenerate: _regenerate,
        ),
        const SizedBox(height: 24),
        _InlineAddForm(onAdd: _addItem),
        const SizedBox(height: 24),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (f, label) in const [(ChecklistFilter.all, 'All'), (ChecklistFilter.todo, 'To pack'), (ChecklistFilter.packed, 'Packed')])
            ChoiceChip(
              label: Text(label),
              selected: _filter == f,
              showCheckmark: false,
              labelStyle: TextStyle(fontSize: 13, color: _filter == f ? Colors.white : ink, fontWeight: FontWeight.w600),
              onSelected: (_) => setState(() => _filter = f),
            ),
        ]),
        const SizedBox(height: 24),
        if (items.isEmpty)
          Card(
            child: EmptyState(
              icon: Icons.checklist_outlined,
              title: 'The checklist is empty',
              message: online ? 'Use "Regenerate from preferences" or add your own items.' : 'It will be generated by the server once this trip syncs.',
            ),
          )
        else if (groups.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(child: Text(_filter == ChecklistFilter.packed ? 'Nothing packed yet' : 'Everything is packed', style: const TextStyle(color: muted))),
          )
        else
          for (var i = 0; i < groups.length; i += 2) ...[
            if (i > 0) const SizedBox(height: 16),
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(child: card(groups[i])),
                const SizedBox(width: 16),
                Expanded(child: i + 1 < groups.length ? card(groups[i + 1]) : const SizedBox.shrink()),
              ]),
            ),
          ],
      ],
    );
  }

  Widget _content(List<ChecklistItem> items) {
    final online = ref.watch(onlineProvider);
    final progress = checklistProgress(items);
    final groups = groupChecklist(items, _filter);

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            _HeaderCard(
              progress: progress,
              trip: trip,
              context: _context,
              online: online,
              regenerating: _regenerating,
              onRegenerate: _regenerate,
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              for (final (f, label) in const [(ChecklistFilter.all, 'All'), (ChecklistFilter.todo, 'To pack'), (ChecklistFilter.packed, 'Packed')])
                ChoiceChip(
                  label: Text(label),
                  selected: _filter == f,
                  showCheckmark: false,
                  labelStyle: TextStyle(fontSize: 13, color: _filter == f ? Colors.white : ink, fontWeight: FontWeight.w600),
                  onSelected: (_) => setState(() => _filter = f),
                ),
            ]),
            const SizedBox(height: 12),
            if (items.isEmpty)
              Card(
                child: EmptyState(
                  icon: Icons.checklist_outlined,
                  title: 'The checklist is empty',
                  message: online ? 'Use "Regenerate from preferences" or add your own items.' : 'It will be generated by the server once this trip syncs.',
                ),
              )
            else if (groups.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Center(child: Text(_filter == ChecklistFilter.packed ? 'Nothing packed yet' : 'Everything is packed', style: const TextStyle(color: muted))),
              )
            else
              for (final g in groups) ...[
                _CategoryCard(
                  group: g,
                  onToggle: _toggle,
                  onEdit: (i) => _openForm(item: i),
                  onDelete: _delete,
                ),
                const SizedBox(height: 12),
              ],
          ],
        ),
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.progress,
    required this.trip,
    required this.context,
    required this.online,
    required this.regenerating,
    required this.onRegenerate,
  });

  final ChecklistProgress progress;
  final Trip trip;
  final Map<String, dynamic>? context;
  final bool online;
  final bool regenerating;
  final VoidCallback onRegenerate;

  @override
  Widget build(BuildContext ctx) {
    final c = context;
    final season = c == null ? '' : str(c['season']);
    final duration = c == null ? 0 : integer(c['duration']);
    final abroad = c != null && boolean(c['isAbroad']);
    if (isWebLayout(ctx)) {
      final regenerate = Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: webSmallButton, padding: const EdgeInsets.symmetric(horizontal: 14)),
          onPressed: online && !regenerating ? onRegenerate : null,
          icon: regenerating
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.refresh, size: 18),
          label: const Text('Regenerate from preferences'),
        ),
        const SizedBox(height: 6),
        Text(
          online ? 'Adds new items; never removes the ones you edited or ticked.' : 'Regeneration needs a connection.',
          textAlign: TextAlign.end,
          style: const TextStyle(color: muted, fontSize: 12),
        ),
      ]);
      return SectionCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Packed', style: TextStyle(color: muted, fontSize: 14)),
                Text('${progress.packed} / ${progress.total}', style: Theme.of(ctx).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Semantics(
                  label: 'Items packed',
                  value: '${progress.percent}%',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: progress.total == 0 ? 0 : progress.packed / progress.total,
                      minHeight: 10,
                      backgroundColor: line,
                      valueColor: const AlwaysStoppedAnimation(brand),
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(width: 24),
            Flexible(child: regenerate),
          ]),
          if (c != null) ...[
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              const Icon(Icons.auto_awesome, size: 15, color: brand, semanticLabel: 'Generated for'),
              const Text('Generated for:', style: TextStyle(color: muted, fontSize: 12)),
              if (season.isNotEmpty) TagBadge(capitalize(season)),
              if (duration > 0) TagBadge('$duration ${duration == 1 ? 'day' : 'days'}'),
              TagBadge(capitalize(trip.preferences.tripType)),
              if (abroad) const TagBadge('Abroad'),
              for (final a in trip.preferences.activities) TagBadge(capitalize(a)),
            ]),
          ],
        ]),
      );
    }
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Packed', style: TextStyle(color: muted, fontSize: 13)),
        Text('${progress.packed}/${progress.total} packed', style: Theme.of(ctx).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Semantics(
          label: 'Items packed',
          value: '${progress.percent}%',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: progress.total == 0 ? 0 : progress.packed / progress.total,
              minHeight: 10,
              backgroundColor: line,
              valueColor: const AlwaysStoppedAnimation(brand),
            ),
          ),
        ),
        if (c != null) ...[
          const SizedBox(height: 14),
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Icon(Icons.auto_awesome, size: 15, color: brand, semanticLabel: 'Generated for'),
            if (season.isNotEmpty) TagBadge(capitalize(season)),
            if (duration > 0) TagBadge('$duration ${duration == 1 ? 'day' : 'days'}'),
            TagBadge(abroad ? 'Abroad: yes' : 'Abroad: no'),
            TagBadge(capitalize(trip.preferences.tripType)),
            for (final a in trip.preferences.activities) TagBadge(capitalize(a)),
          ]),
        ],
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: online && !regenerating ? onRegenerate : null,
          icon: regenerating
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.refresh, size: 18),
          label: const Text('Regenerate from preferences'),
        ),
        const SizedBox(height: 6),
        Text(
          online ? 'Adds new items; never removes the ones you edited or ticked.' : 'Regeneration needs a connection.',
          style: const TextStyle(color: muted, fontSize: 12),
        ),
      ]),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.group, required this.onToggle, required this.onEdit, required this.onDelete});

  final ChecklistGroup group;
  final void Function(ChecklistItem item, bool packed) onToggle;
  final void Function(ChecklistItem item) onEdit;
  final void Function(ChecklistItem item) onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Semantics(
            header: true,
            child: Text.rich(TextSpan(children: [
              TextSpan(text: capitalize(group.category), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              TextSpan(text: '  (${group.items.length})', style: const TextStyle(color: muted, fontSize: 13)),
            ])),
          ),
        ),
        for (final item in group.items) ...[
          const Divider(),
          _ItemRow(item: item, onToggle: onToggle, onEdit: onEdit, onDelete: onDelete),
        ],
      ]),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.onToggle, required this.onEdit, required this.onDelete});

  final ChecklistItem item;
  final void Function(ChecklistItem item, bool packed) onToggle;
  final void Function(ChecklistItem item) onEdit;
  final void Function(ChecklistItem item) onDelete;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onToggle(item, !item.isPacked),
      onLongPress: () => onEdit(item),
      child: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Row(children: [
          Checkbox(value: item.isPacked, onChanged: (v) => onToggle(item, v ?? false)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text.rich(TextSpan(children: [
                TextSpan(
                  text: item.label,
                  style: TextStyle(
                    fontSize: 14,
                    color: item.isPacked ? muted : ink,
                    decoration: item.isPacked ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (item.quantity > 1) TextSpan(text: '  x${item.quantity}', style: const TextStyle(color: muted, fontSize: 13)),
              ])),
            ),
          ),
          if (item.source == 'generated')
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: item.isEdited ? const TagBadge('edited', color: muted) : const TagBadge('auto'),
            ),
          if (isWebLayout(context)) ...[
            IconButton(tooltip: 'Edit ${item.label}', onPressed: () => onEdit(item), visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit_outlined, size: 18, color: muted)),
            IconButton(tooltip: 'Delete ${item.label}', onPressed: () => onDelete(item), visualDensity: VisualDensity.compact, icon: const Icon(Icons.delete_outline, size: 18, color: muted)),
            const SizedBox(width: 4),
          ] else
            PopupMenuButton<String>(
              tooltip: 'Actions for ${item.label}',
              onSelected: (v) => v == 'edit' ? onEdit(item) : onDelete(item),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
        ]),
      ),
    );
  }
}

/// Add / edit sheet content. [onSave] persists locally; the sheet closes when it returns.
class _ItemForm extends StatefulWidget {
  const _ItemForm({required this.item, required this.onSave});

  final ChecklistItem? item;
  final Future<void> Function(String label, int quantity, String category) onSave;

  @override
  State<_ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends State<_ItemForm> {
  late final TextEditingController _label = TextEditingController(text: widget.item?.label ?? '');
  late final TextEditingController _quantity = TextEditingController(text: '${widget.item?.quantity ?? 1}');
  late String _category = checklistCategories.contains(widget.item?.category) ? widget.item!.category : 'other';
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _label.dispose();
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final label = _label.text.trim();
    if (label.isEmpty) {
      setState(() => _error = 'Enter a name for the item');
      return;
    }
    final quantity = (int.tryParse(_quantity.text.trim()) ?? 1).clamp(1, 999);
    setState(() => _saving = true);
    try {
      await widget.onSave(label, quantity, _category);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      toast(errorMessage(e), error: true);
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (item != null && item.source == 'generated')
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text('Edited items are kept when the list is regenerated.', style: TextStyle(color: muted, fontSize: 13)),
        ),
      FieldBox(
        label: 'Item',
        child: TextField(
          controller: _label,
          autofocus: item == null,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(hintText: 'e.g. Snorkel', errorText: _error),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          onSubmitted: (_) => _submit(),
        ),
      ),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: FieldBox(
            label: 'Quantity',
            child: TextField(
              controller: _quantity,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: FieldBox(
            label: 'Category',
            child: DropdownButtonFormField<String>(
              initialValue: _category,
              isExpanded: true,
              items: [for (final c in checklistCategories) DropdownMenuItem(value: c, child: Text(capitalize(c)))],
              onChanged: (v) => setState(() => _category = v ?? _category),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 20),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(item == null ? 'Add' : 'Save'),
        ),
      ]),
    ]);
  }
}

/// Web layout: the "Add an item" form shown inline above the list (like the PWA).
class _InlineAddForm extends StatefulWidget {
  const _InlineAddForm({required this.onAdd});

  final Future<void> Function(String label, int quantity, String category) onAdd;

  @override
  State<_InlineAddForm> createState() => _InlineAddFormState();
}

class _InlineAddFormState extends State<_InlineAddForm> {
  final _label = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  String _category = 'other';
  bool _saving = false;

  @override
  void dispose() {
    _label.dispose();
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final label = _label.text.trim();
    if (label.isEmpty || _saving) return;
    final quantity = (int.tryParse(_quantity.text.trim()) ?? 1).clamp(1, 999);
    setState(() => _saving = true);
    try {
      await widget.onAdd(label, quantity, _category);
      _label.clear();
      _quantity.text = '1';
    } catch (e) {
      toast(errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final labelField = FieldBox(
      label: 'Add an item',
      child: TextField(
        controller: _label,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(hintText: 'e.g. Snorkel', isDense: true),
        onSubmitted: (_) => _submit(),
      ),
    );
    final quantityField = FieldBox(
      label: 'Qty',
      child: TextField(
        controller: _quantity,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(isDense: true),
        onSubmitted: (_) => _submit(),
      ),
    );
    final categoryField = FieldBox(
      label: 'Category',
      child: DropdownButtonFormField<String>(
        initialValue: _category,
        isExpanded: true,
        decoration: const InputDecoration(isDense: true),
        items: [for (final c in checklistCategories) DropdownMenuItem(value: c, child: Text(capitalize(c)))],
        onChanged: (v) => setState(() => _category = v ?? _category),
      ),
    );
    final addButton = FilledButton.icon(onPressed: _saving ? null : _submit, icon: const Icon(Icons.add, size: 18), label: const Text('Add'));

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: line)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: labelField),
        const SizedBox(width: 8),
        SizedBox(width: 80, child: quantityField),
        const SizedBox(width: 8),
        SizedBox(width: 160, child: categoryField),
        const SizedBox(width: 8),
        addButton,
      ]),
    );
  }
}
