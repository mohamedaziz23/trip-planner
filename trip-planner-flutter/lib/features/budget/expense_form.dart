import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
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
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../../core/util/object_id.dart';
import 'expense_summary.dart' show formerParticipant;

/// Opens the "New expense" / "Edit expense" sheet.
Future<void> showExpenseForm(BuildContext context, Trip trip, {Expense? initial}) => showFormSheet<void>(
      context,
      title: initial == null ? 'New expense' : 'Edit expense',
      builder: (_) => ExpenseForm(trip: trip, initial: initial),
    );

class ExpenseForm extends ConsumerStatefulWidget {
  const ExpenseForm({super.key, required this.trip, this.initial});

  final Trip trip;
  final Expense? initial;

  @override
  ConsumerState<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<ExpenseForm> {
  late final TextEditingController _label;
  late final TextEditingController _amount;
  late String _currency;
  late String _category;
  late DateTime _date; // UTC midnight
  late String _paidBy;
  late Set<String> _split;
  String? _receiptUrl;

  String? _labelError;
  String? _amountError;
  String? _splitError;
  bool _saving = false;
  bool _uploading = false;

  Trip get trip => widget.trip;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    final memberIds = trip.members.map((m) => m.user.id).toList();
    final userId = ref.read(authProvider).user?.id;
    _label = TextEditingController(text: initial?.label ?? '');
    _amount = TextEditingController(text: initial == null ? '' : _plain(initial.amount));
    _currency = initial?.currency ?? trip.baseCurrency;
    _category = initial?.category ?? 'food';
    final d = initial?.date ?? DateTime.now();
    _date = initial != null ? DateTime.utc(d.year, d.month, d.day) : utcDay(d);
    _paidBy = initial?.paidBy.id ?? (userId != null && memberIds.contains(userId) ? userId : (memberIds.isNotEmpty ? memberIds.first : (userId ?? '')));
    _split = {...(initial != null && initial.splitBetween.isNotEmpty ? initial.splitBetween : memberIds)};
    _receiptUrl = initial?.receiptUrl;
  }

  @override
  void dispose() {
    _label.dispose();
    _amount.dispose();
    super.dispose();
  }

  static String _plain(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  bool get _canUseCamera => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _pickReceipt(ImageSource source) async {
    try {
      final file = await ImagePicker().pickImage(source: source, maxWidth: 2000, imageQuality: 85);
      if (file == null) return;
      setState(() => _uploading = true);
      final urls = await ref.read(apiClientProvider).uploadImages([file], folder: 'receipts');
      if (!mounted) return;
      if (urls.isNotEmpty) setState(() => _receiptUrl = urls.first);
    } catch (e) {
      toast(errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _chooseDate() async {
    final picked = await pickDate(context, initial: DateTime(_date.year, _date.month, _date.day));
    if (picked != null) setState(() => _date = utcDay(picked));
  }

  Future<void> _submit() async {
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', '.')) ?? 0;
    setState(() {
      _labelError = _label.text.trim().isEmpty ? 'What was it for?' : null;
      _amountError = amount > 0 ? null : 'Enter an amount greater than 0';
      _splitError = _split.isEmpty ? 'Split between at least one person' : null;
    });
    if (_labelError != null || _amountError != null || _splitError != null) return;

    setState(() => _saving = true);
    try {
      final sync = ref.read(syncProvider.notifier);
      // keep the members' order for a stable payload
      final split = [
        for (final m in trip.members)
          if (_split.contains(m.user.id)) m.user.id,
        for (final id in _split)
          if (!trip.members.any((m) => m.user.id == id)) id,
      ];
      final payload = <String, dynamic>{
        'label': _label.text.trim(),
        'amount': amount,
        'currency': _currency,
        'category': _category,
        'date': _date.toIso8601String(),
        'paidBy': _paidBy,
        'splitBetween': split,
        'receiptUrl': _receiptUrl,
      };
      final conversion = sync.estimateInBase(amount, _currency, trip.baseCurrency);
      final payerMatches = trip.members.where((m) => m.user.id == _paidBy);
      final payerName = payerMatches.isNotEmpty ? payerMatches.first.user.name : (widget.initial?.paidBy.id == _paidBy ? widget.initial!.paidBy.name : '…');
      final display = <String, dynamic>{
        'amountInBase': conversion.amountInBase,
        'rateUsed': conversion.rateUsed,
        'pendingConversion': conversion.estimated,
        'paidBy': {'_id': _paidBy, 'name': payerName},
      };
      final initial = widget.initial;
      if (initial != null) {
        await sync.updateDoc(Entity.expenses, trip.id, initial.id, payload, localExtra: display);
        toast('Expense updated');
      } else {
        await sync.createDoc(Entity.expenses, trip.id, {'_id': objectId(), 'trip': trip.id, ...payload, ...display}, payload);
        toast('Expense added');
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      toast(errorMessage(e), error: true);
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    final members = trip.members;
    final currencyOptions = currencies.contains(_currency) ? currencies : [_currency, ...currencies];
    final payerKnown = members.any((m) => m.user.id == _paidBy);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FieldBox(
        label: 'Description',
        child: TextField(
          controller: _label,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: 'Dinner at the harbour', errorText: _labelError),
          onChanged: (_) {
            if (_labelError != null) setState(() => _labelError = null);
          },
        ),
      ),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: FieldBox(
            label: 'Amount',
            child: TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(errorText: _amountError, errorMaxLines: 2),
              onChanged: (_) {
                if (_amountError != null) setState(() => _amountError = null);
              },
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FieldBox(
            label: 'Currency',
            hint: _currency != trip.baseCurrency ? 'Converted to ${trip.baseCurrency}' : null,
            child: DropdownButtonFormField<String>(
              initialValue: _currency,
              isExpanded: true,
              items: [for (final c in currencyOptions) DropdownMenuItem(value: c, child: Text(c))],
              onChanged: (v) => setState(() => _currency = v ?? _currency),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: FieldBox(
            label: 'Category',
            child: DropdownButtonFormField<String>(
              initialValue: _category,
              isExpanded: true,
              items: [for (final c in expenseCategories) DropdownMenuItem(value: c, child: Text(capitalize(c)))],
              onChanged: (v) => setState(() => _category = v ?? _category),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FieldBox(
            label: 'Date',
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), alignment: Alignment.centerLeft),
              onPressed: _chooseDate,
              icon: const Icon(Icons.calendar_today_outlined, size: 18),
              label: Text(formatDate(_date)),
            ),
          ),
        ),
      ]),
      const SizedBox(height: 14),
      FieldBox(
        label: 'Paid by',
        child: DropdownButtonFormField<String>(
          initialValue: _paidBy.isEmpty ? null : _paidBy,
          isExpanded: true,
          items: [
            for (final m in members) DropdownMenuItem(value: m.user.id, child: Text(m.user.name)),
            if (!payerKnown && _paidBy.isNotEmpty) DropdownMenuItem(value: _paidBy, child: Text(widget.initial?.paidBy.name ?? formerParticipant)),
          ],
          onChanged: (v) => setState(() => _paidBy = v ?? _paidBy),
        ),
      ),
      const SizedBox(height: 14),
      const Text('Split between', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
      for (final m in members)
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(m.user.name),
          value: _split.contains(m.user.id),
          onChanged: (v) => setState(() {
            if (v ?? false) {
              _split.add(m.user.id);
            } else {
              _split.remove(m.user.id);
            }
            _splitError = null;
          }),
        ),
      if (_splitError != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(_splitError!, style: const TextStyle(color: danger, fontSize: 12))),
      const SizedBox(height: 14),
      const Text('Receipt photo', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
      const SizedBox(height: 6),
      if (_receiptUrl != null)
        Row(children: [
          NetImage(_receiptUrl, width: 64, height: 64, radius: 8),
          const SizedBox(width: 12),
          TextButton(onPressed: () => setState(() => _receiptUrl = null), child: const Text('Remove')),
        ])
      else if (_uploading)
        const Row(children: [
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 10),
          Text('Uploading...', style: TextStyle(color: muted)),
        ])
      else if (online)
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(onPressed: () => _pickReceipt(ImageSource.gallery), icon: const Icon(Icons.attach_file, size: 18), label: const Text('Attach a photo')),
          if (_canUseCamera)
            OutlinedButton.icon(onPressed: () => _pickReceipt(ImageSource.camera), icon: const Icon(Icons.photo_camera_outlined, size: 18), label: const Text('Take a photo')),
        ])
      else
        const Text('Receipts need a connection', style: TextStyle(color: muted, fontSize: 13)),
      const SizedBox(height: 20),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        const SizedBox(width: 8),
        FilledButton(
          onPressed: _saving || _uploading ? null : _submit,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(widget.initial == null ? 'Add expense' : 'Save'),
        ),
      ]),
    ]);
  }
}

