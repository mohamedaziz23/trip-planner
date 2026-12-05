import 'package:material_ui/material_ui.dart';

import '../../core/models/trip.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import 'trip_form_values.dart';

/// Create / edit a trip: the essentials, then the preferences that drive the packing list.
class TripForm extends StatefulWidget {
  const TripForm({super.key, this.initial, this.defaultCurrency, required this.submitLabel, required this.onSubmit});

  final TripFormValues? initial;

  /// Pre-selected currency of a new trip (the user's own).
  final String? defaultCurrency;
  final String submitLabel;
  final Future<void> Function(TripFormValues values) onSubmit;

  @override
  State<TripForm> createState() => _TripFormState();
}

class _TripFormState extends State<TripForm> {
  late final TextEditingController _title;
  late final TextEditingController _destination;
  late final TextEditingController _budget;
  late String _country;
  late String _currency;
  DateTime? _start;
  DateTime? _end;
  late String _tripType;
  late Set<String> _activities;
  late String _accommodation;
  late String _transport;
  late int _adults;
  late int _children;
  late int _infants;
  late Set<String> _needs;
  final Map<String, String> _errors = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final v = widget.initial;
    final p = v?.preferences ?? const TripPreferences();
    _title = TextEditingController(text: v?.title ?? '');
    _destination = TextEditingController(text: v?.destination ?? '');
    _budget = TextEditingController(text: v == null || v.budget == 0 ? '' : _trimZero(v.budget));
    _country = v?.country ?? 'FR';
    _currency = v?.baseCurrency ?? widget.defaultCurrency ?? 'EUR';
    _start = v?.startDate;
    _end = v?.endDate;
    _tripType = p.tripType;
    _activities = {...p.activities};
    _accommodation = p.accommodation;
    _transport = p.transport;
    _adults = p.adults;
    _children = p.children;
    _infants = p.infants;
    _needs = {...p.specialNeeds};
  }

  @override
  void dispose() {
    _title.dispose();
    _destination.dispose();
    _budget.dispose();
    super.dispose();
  }

  static String _trimZero(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  Future<void> _pickDate(bool isStart) async {
    final current = (isStart ? _start : _end) ?? _start ?? DateTime.now();
    final picked = await pickDate(context, initial: current.toUtc().isBefore(DateTime(2000)) ? DateTime.now() : DateTime(current.year, current.month, current.day));
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _start = utcDay(picked);
        if (_end != null && _end!.isBefore(_start!)) _end = _start;
      } else {
        _end = utcDay(picked);
      }
    });
  }

  Future<void> _submit() async {
    final errs = <String, String>{};
    if (_title.text.trim().length < 2) errs['title'] = 'Give the trip a name';
    if (_destination.text.trim().length < 2) errs['destination'] = 'Where are you going?';
    if (_start == null) errs['startDate'] = 'Choose a start date';
    if (_end == null) errs['endDate'] = 'Choose an end date';
    if (_start != null && _end != null && _end!.isBefore(_start!)) errs['endDate'] = 'The end date must be after the start date';
    final budget = _budget.text.trim().isEmpty ? 0.0 : double.tryParse(_budget.text.trim().replaceAll(',', '.'));
    if (budget == null || budget < 0) errs['budget'] = 'Enter a valid budget (0 = no budget tracking)';
    if (_adults + _children < 1) errs['travellers'] = 'At least one traveller';
    setState(() => _errors
      ..clear()
      ..addAll(errs));
    if (errs.isNotEmpty) return;

    setState(() => _saving = true);
    try {
      await widget.onSubmit(TripFormValues(
        title: _title.text.trim(),
        destination: _destination.text.trim(),
        country: _country,
        startDate: _start!,
        endDate: _end!,
        budget: budget!,
        baseCurrency: _currency,
        preferences: TripPreferences(
          tripType: _tripType,
          activities: _activities.toList(),
          accommodation: _accommodation,
          transport: _transport,
          adults: _adults,
          children: _children,
          infants: _infants,
          specialNeeds: _needs.toList(),
        ),
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _dateButton(String label, DateTime? value, String errorKey, bool isStart) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FieldBox(
            label: label,
            child: OutlinedButton.icon(
              onPressed: () => _pickDate(isStart),
              icon: const Icon(Icons.calendar_today_outlined, size: 18),
              label: Align(alignment: Alignment.centerLeft, child: Text(dateLabel(value))),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                alignment: Alignment.centerLeft,
                side: BorderSide(color: _errors[errorKey] != null ? danger : line),
              ),
            ),
          ),
          if (_errors[errorKey] != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_errors[errorKey]!, style: const TextStyle(color: danger, fontSize: 12))),
        ]),
      );

  Widget _counter(String label, String hint, int value, ValueChanged<int> onChanged) => Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(hint, style: const TextStyle(color: muted, fontSize: 12)),
          ]),
        ),
        IconButton.outlined(
          tooltip: 'Fewer $label',
          onPressed: value > 0 ? () => onChanged(value - 1) : null,
          icon: const Icon(Icons.remove),
        ),
        SizedBox(width: 36, child: Center(child: Text('$value', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)))),
        IconButton.outlined(
          tooltip: 'More $label',
          onPressed: value < 50 ? () => onChanged(value + 1) : null,
          icon: const Icon(Icons.add),
        ),
      ]);

  Widget _chips(List<String> all, Set<String> selected) => Wrap(spacing: 8, runSpacing: 8, children: [
        for (final item in all)
          FilterChip(
            label: Text(capitalize(item)),
            selected: selected.contains(item),
            showCheckmark: false,
            selectedColor: brandLight,
            onSelected: (on) => setState(() => on ? selected.add(item) : selected.remove(item)),
          ),
      ]);

  @override
  Widget build(BuildContext context) {
    final countryItems = [
      if (!countries.any((c) => c.$1 == _country)) DropdownMenuItem(value: _country, child: Text(countryName(_country))),
      for (final c in countries) DropdownMenuItem(value: c.$1, child: Text(c.$2, overflow: TextOverflow.ellipsis)),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('The trip', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      TextField(controller: _title, textCapitalization: TextCapitalization.sentences, decoration: InputDecoration(labelText: 'Trip name', errorText: _errors['title'])),
      const SizedBox(height: 12),
      TextField(controller: _destination, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: 'Destination', hintText: 'Heraklion', errorText: _errors['destination'])),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        initialValue: _country,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Country'),
        items: countryItems,
        onChanged: (v) => setState(() => _country = v ?? _country),
      ),
      const SizedBox(height: 12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _dateButton('Start date', _start, 'startDate', true),
        const SizedBox(width: 12),
        _dateButton('End date', _end, 'endDate', false),
      ]),
      const SizedBox(height: 12),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          flex: 3,
          child: TextField(
            controller: _budget,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Total budget', helperText: '0 = no budget tracking', errorText: _errors['budget']),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: DropdownButtonFormField<String>(
            initialValue: _currency,
            decoration: const InputDecoration(labelText: 'Currency'),
            items: [for (final c in {...currencies, _currency}) DropdownMenuItem(value: c, child: Text(c))],
            onChanged: (v) => setState(() => _currency = v ?? _currency),
          ),
        ),
      ]),
      const Padding(padding: EdgeInsets.only(top: 4), child: Text('Every expense is converted to the base currency.', style: TextStyle(color: muted, fontSize: 12))),
      const SizedBox(height: 24),
      Text('Trip preferences', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      const Text('They drive the packing list generated for you.', style: TextStyle(color: muted, fontSize: 13)),
      const SizedBox(height: 12),
      FieldBox(
        label: 'Type of trip',
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in tripTypes)
            ChoiceChip(
              label: Text(capitalize(t)),
              selected: _tripType == t,
              showCheckmark: false,
              selectedColor: brandLight,
              onSelected: (_) => setState(() => _tripType = t),
            ),
        ]),
      ),
      const SizedBox(height: 16),
      FieldBox(label: 'Activities', child: _chips(activities, _activities)),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: _accommodation,
            decoration: const InputDecoration(labelText: 'Accommodation'),
            items: [for (final a in accommodations) DropdownMenuItem(value: a, child: Text(capitalize(a)))],
            onChanged: (v) => setState(() => _accommodation = v ?? _accommodation),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: _transport,
            decoration: const InputDecoration(labelText: 'Transport'),
            items: [for (final t in transports) DropdownMenuItem(value: t, child: Text(capitalize(t)))],
            onChanged: (v) => setState(() => _transport = v ?? _transport),
          ),
        ),
      ]),
      const SizedBox(height: 16),
      FieldBox(
        label: 'Travellers',
        child: Column(children: [
          _counter('Adults', '18 and over', _adults, (v) => setState(() => _adults = v)),
          const SizedBox(height: 8),
          _counter('Children', '2 to 17', _children, (v) => setState(() => _children = v)),
          const SizedBox(height: 8),
          _counter('Infants', 'Under 2', _infants, (v) => setState(() => _infants = v)),
          if (_errors['travellers'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Align(alignment: Alignment.centerLeft, child: Text(_errors['travellers']!, style: const TextStyle(color: danger, fontSize: 12)))),
        ]),
      ),
      const SizedBox(height: 16),
      FieldBox(label: 'Special needs', child: _chips(specialNeeds, _needs)),
      const SizedBox(height: 24),
      FilledButton(
        onPressed: _saving ? null : _submit,
        child: _saving ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Text(widget.submitLabel),
      ),
    ]);
  }
}

/// Summary line "2 adults, 1 child, 1 infant".
String travellersLabel(TripPreferences p) {
  final parts = [
    if (p.adults > 0) '${p.adults} adult${p.adults > 1 ? 's' : ''}',
    if (p.children > 0) '${p.children} child${p.children > 1 ? 'ren' : ''}',
    if (p.infants > 0) '${p.infants} infant${p.infants > 1 ? 's' : ''}',
  ];
  return parts.join(', ');
}

/// Trip shown in a short "type · stay · transport" line.
String preferencesLabel(Trip t) => '${capitalize(t.preferences.tripType)} · ${capitalize(t.preferences.accommodation)} · ${capitalize(t.preferences.transport)}';
