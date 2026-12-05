import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/models/trip_docs.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import 'itinerary_logic.dart';
import 'map_picker_page.dart';

/// One result of `GET /geocode?q=`.
class GeoResult {
  const GeoResult({required this.name, required this.address, required this.lat, required this.lng});

  final String name;
  final String address;
  final double lat;
  final double lng;

  static GeoResult? tryParse(Map<String, dynamic> j) {
    final lat = dblOrNull(j['lat']);
    final lng = dblOrNull(j['lng']);
    if (lat == null || lng == null) return null;
    return GeoResult(name: str(j['name']), address: str(j['address']), lat: lat, lng: lng);
  }
}

/// Add / edit form of a place. Counterpart of `trip-planner-web/src/components/trips/PlaceForm.tsx`.
/// Meant for `showFormSheet`; closes itself once [onSubmit] succeeded.
class PlaceForm extends ConsumerStatefulWidget {
  const PlaceForm({
    super.key,
    this.initial,
    required this.days,
    required this.defaultDay,
    required this.currency,
    required this.existing,
    required this.onSubmit,
  });

  final Place? initial;
  final int days;
  final int? defaultDay;
  final String currency;

  /// Other places of the trip (shown on the map picker).
  final List<Place> existing;
  final Future<void> Function(PlaceValues values) onSubmit;

  @override
  ConsumerState<PlaceForm> createState() => _PlaceFormState();
}

class _PlaceFormState extends ConsumerState<PlaceForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _query = TextEditingController();
  late final TextEditingController _name;
  late final TextEditingController _address;
  late final TextEditingController _lat;
  late final TextEditingController _lng;
  late final TextEditingController _duration;
  late final TextEditingController _cost;
  late final TextEditingController _notes;
  late String _category;

  /// 0 = not scheduled
  late int _day;
  String? _startTime;

  Timer? _debounce;
  int _searchToken = 0;
  List<GeoResult> _results = const [];
  bool _searching = false;
  String? _searchError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final p = widget.initial;
    _name = TextEditingController(text: p?.name ?? '');
    _address = TextEditingController(text: p?.address ?? '');
    _lat = TextEditingController(text: p == null ? '' : p.lat.toString());
    _lng = TextEditingController(text: p == null ? '' : p.lng.toString());
    _duration = TextEditingController(text: '${p?.durationMin ?? 60}');
    _cost = TextEditingController(text: p == null ? '0' : _num(p.estimatedCost));
    _notes = TextEditingController(text: p?.notes ?? '');
    _category = p?.category ?? 'sight';
    _day = (p == null ? widget.defaultDay : p.day) ?? 0;
    _startTime = p?.startTime;
  }

  static String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in [_query, _name, _address, _lat, _lng, _duration, _cost, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------------ geocoding
  void _onQueryChanged(String text) {
    _debounce?.cancel();
    final q = text.trim();
    if (q.length < 2) {
      _searchToken++;
      setState(() {
        _results = const [];
        _searching = false;
        _searchError = null;
      });
      return;
    }
    if (!ref.read(onlineProvider)) return;
    _debounce = Timer(const Duration(milliseconds: 500), () => _search(q));
  }

  Future<void> _search(String q) async {
    final token = ++_searchToken;
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final data = await ref.read(apiClientProvider).get('/geocode', query: {'q': q});
      if (!mounted || token != _searchToken) return;
      setState(() {
        _results = asMapList(data).map(GeoResult.tryParse).whereType<GeoResult>().toList();
        _searching = false;
        if (_results.isEmpty) _searchError = 'No result. Try another search or pick the point on the map.';
      });
    } catch (_) {
      if (!mounted || token != _searchToken) return;
      setState(() {
        _results = const [];
        _searching = false;
        _searchError = 'Geocoding unavailable, pick the point on the map';
      });
    }
  }

  void _choose(GeoResult r) {
    _debounce?.cancel();
    _searchToken++;
    setState(() {
      _lat.text = r.lat.toString();
      _lng.text = r.lng.toString();
      _address.text = r.address;
      if (_name.text.trim().isEmpty) _name.text = r.name;
      _results = const [];
      _searchError = null;
      _searching = false;
      _query.clear();
    });
  }

  Future<void> _pickOnMap() async {
    final lat = parseCoordinate(_lat.text);
    final lng = parseCoordinate(_lng.text);
    final valid = lat != null && lng != null && validateLatitude(_lat.text) == null && validateLongitude(_lng.text) == null;
    final others = widget.existing.where((p) => p.id != widget.initial?.id).toList();
    final picked = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => MapPickerPage(initial: valid ? LatLng(lat, lng) : null, existing: others)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _lat.text = picked.latitude.toString();
      _lng.text = picked.longitude.toString();
    });
  }

  // ------------------------------------------------------------------ time
  Future<void> _pickTime() async {
    final current = parseHm(_startTime);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current?.$1 ?? 9, minute: current?.$2 ?? 0),
      builder: (ctx, child) => MediaQuery(data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true), child: child ?? const SizedBox.shrink()),
    );
    if (picked != null && mounted) setState(() => _startTime = formatHm(picked.hour, picked.minute));
  }

  // ------------------------------------------------------------------ submit
  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final lat = parseCoordinate(_lat.text);
    final lng = parseCoordinate(_lng.text);
    if (lat == null || lng == null) return;
    setState(() => _saving = true);
    try {
      await widget.onSubmit(PlaceValues(
        name: _name.text.trim(),
        lat: lat,
        lng: lng,
        address: _address.text.trim(),
        category: _category,
        day: _day == 0 ? null : _day,
        startTime: _startTime,
        durationMin: int.tryParse(_duration.text.trim()) ?? 0,
        estimatedCost: parseCoordinate(_cost.text) ?? 0,
        notes: _notes.text,
      ));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      toast(errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    final categories = {...placeCategories, _category}.toList();
    final dayValues = <int>{0, for (var d = 1; d <= widget.days; d++) d, _day}.toList()..sort();

    return Form(
      key: _formKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        TextField(
          controller: _query,
          enabled: online,
          textInputAction: TextInputAction.search,
          onChanged: _onQueryChanged,
          onSubmitted: (v) {
            _debounce?.cancel();
            if (v.trim().length >= 2 && online) _search(v.trim());
          },
          decoration: InputDecoration(
            labelText: 'Search a place',
            hintText: online ? 'Address or landmark' : 'Search needs a connection - pick the point on the map',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searching ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))) : null,
          ),
        ),
        if (_searchError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_searchError!, style: const TextStyle(color: danger, fontSize: 13)),
          ),
        if (_results.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            constraints: const BoxConstraints(maxHeight: 190),
            decoration: BoxDecoration(border: Border.all(color: line), borderRadius: BorderRadius.circular(10)),
            clipBehavior: Clip.antiAlias,
            child: ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: _results.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final r = _results[i];
                return ListTile(
                  dense: true,
                  title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(r.address, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: muted, fontSize: 12)),
                  onTap: () => _choose(r),
                );
              },
            ),
          ),
        const SizedBox(height: 10),
        OutlinedButton.icon(onPressed: _pickOnMap, icon: const Icon(Icons.pin_drop_outlined), label: const Text('Pick on map')),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextFormField(
              controller: _lat,
              keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
              decoration: const InputDecoration(labelText: 'Latitude'),
              validator: validateLatitude,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextFormField(
              controller: _lng,
              keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
              decoration: const InputDecoration(labelText: 'Longitude'),
              validator: validateLongitude,
            ),
          ),
        ]),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('Search for the place, pick it on the map, or type its coordinates.', style: TextStyle(color: muted, fontSize: 12)),
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Name'),
          validator: (v) {
            final t = (v ?? '').trim();
            if (t.isEmpty) return 'Give the place a name';
            if (t.length > 120) return 'At most 120 characters';
            return null;
          },
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _address,
          inputFormatters: [LengthLimitingTextInputFormatter(300)],
          decoration: const InputDecoration(labelText: 'Address'),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _category,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Category'),
          items: [for (final c in categories) DropdownMenuItem(value: c, child: Text(capitalize(c)))],
          onChanged: (v) => setState(() => _category = v ?? _category),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<int>(
          initialValue: _day,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Day'),
          items: [for (final d in dayValues) DropdownMenuItem(value: d, child: Text(d == 0 ? 'Unscheduled' : 'Day $d'))],
          onChanged: (v) => setState(() => _day = v ?? _day),
        ),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: _pickTime,
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: 'Start time',
                  suffixIcon: _startTime == null
                      ? const Icon(Icons.schedule)
                      : IconButton(tooltip: 'Clear start time', icon: const Icon(Icons.close), onPressed: () => setState(() => _startTime = null)),
                ),
                child: Text(_startTime ?? 'Not set', style: TextStyle(color: _startTime == null ? muted : ink)),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextFormField(
              controller: _duration,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
              decoration: const InputDecoration(labelText: 'Duration', suffixText: 'min'),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                if (n == null) return 'Required';
                if (n > 1440) return 'At most 1440';
                return null;
              },
            ),
          ),
        ]),
        const SizedBox(height: 14),
        TextFormField(
          controller: _cost,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: 'Estimated cost', suffixText: widget.currency),
          validator: (v) {
            if ((v ?? '').trim().isEmpty) return null;
            final n = parseCoordinate(v);
            if (n == null) return 'Not a number';
            if (n < 0) return 'Cannot be negative';
            if (n > 1000000) return 'Too large';
            return null;
          },
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _notes,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: [LengthLimitingTextInputFormatter(2000)],
          decoration: const InputDecoration(labelText: 'Notes', alignLabelWithHint: true),
        ),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Text(widget.initial == null ? 'Add place' : 'Save place'),
          ),
        ]),
      ]),
    );
  }
}
