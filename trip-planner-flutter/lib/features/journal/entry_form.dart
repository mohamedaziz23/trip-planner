import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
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
import 'journal_ai.dart';
import 'journal_ai_logic.dart';
import 'journal_logic.dart';

/// Opens the create / edit form of a journal entry in a bottom sheet.
Future<void> showEntryForm(BuildContext context, {required Trip trip, required List<Place> places, JournalEntry? initial}) {
  return showFormSheet<void>(
    context,
    title: initial == null ? 'New journal entry' : 'Edit entry',
    wide: true,
    builder: (_) => EntryForm(trip: trip, places: places, initial: initial),
  );
}

/// Form of a journal entry. Writes go through the offline-first [SyncEngine].
class EntryForm extends ConsumerStatefulWidget {
  const EntryForm({super.key, required this.trip, required this.places, this.initial});

  final Trip trip;
  final List<Place> places;
  final JournalEntry? initial;

  @override
  ConsumerState<EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends ConsumerState<EntryForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _body;
  late DateTime _date; // local calendar day
  late String _mood;
  String? _placeId;
  double? _lat;
  double? _lng;
  late List<String> _photos;
  bool _uploading = false;
  bool _locating = false;
  bool _saving = false;
  bool _enhancing = false;
  bool _hasBody = false;

  /// Until the user picks a mood themselves, it follows what they write (existing entries keep their mood).
  late bool _moodTouched = widget.initial != null;

  /// Live mood detection from the text (like the PWA `autoMood`).
  void _followWords() {
    final hasBody = _body.text.trim().isNotEmpty;
    final suggestion = _moodTouched ? null : suggestMood('${_title.text} ${_body.text}');
    final moodChanged = suggestion != null && suggestion != _mood;
    if (moodChanged || hasBody != _hasBody) {
      setState(() {
        _hasBody = hasBody;
        if (moodChanged) _mood = suggestion;
      });
    }
  }

  /// Sends the draft to the AI, then lets the user accept or discard the improved version.
  Future<void> _enhance() async {
    final title = _title.text.trim();
    final body = _body.text.trim();
    if (body.isEmpty) return;
    setState(() => _enhancing = true);
    try {
      final data = await ref.read(apiClientProvider).post('/trips/${widget.trip.id}/journal/enhance', body: {'title': title, 'body': body});
      final result = EnhanceResult.parse(data, title: title, body: body);
      if (!mounted) return;
      final accepted = await showEnhanceProposal(context, result: result, currentTitle: title, currentBody: body, currentMood: _mood);
      if (accepted == true && mounted) {
        setState(() {
          _title.text = result.title;
          _body.text = result.body;
          if (result.mood != null) {
            _mood = result.mood!;
            _moodTouched = true;
          }
        });
        toast('Entry polished');
      }
    } catch (e) {
      toast(errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _enhancing = false);
    }
  }

  @override
  void initState() {
    super.initState();
    final e = widget.initial;
    _title = TextEditingController(text: e?.title ?? '');
    _body = TextEditingController(text: e?.body ?? '');
    final day = e?.date ?? DateTime.now(); // entry dates are UTC calendar days
    _date = DateTime(day.year, day.month, day.day);
    _mood = moods.any((m) => m.value == e?.mood) ? e!.mood : 'happy';
    _placeId = widget.places.any((p) => p.id == e?.placeId) ? e?.placeId : null;
    _lat = e?.lat;
    _lng = e?.lng;
    _photos = List<String>.of(e?.photos ?? const []);
    _hasBody = _body.text.trim().isNotEmpty;
    _title.addListener(_followWords);
    _body.addListener(_followWords);
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final picked = await pickDate(context, initial: _date);
    if (picked != null) setState(() => _date = DateTime(picked.year, picked.month, picked.day));
  }

  Future<void> _addPhotos() async {
    if (!ref.read(onlineProvider)) {
      toast('Photos need a connection');
      return;
    }
    final remaining = maxJournalPhotos - _photos.length;
    if (remaining <= 0) return;
    setState(() => _uploading = true);
    try {
      final picker = ImagePicker();
      final List<XFile> files;
      if (remaining == 1) {
        final one = await picker.pickImage(source: ImageSource.gallery, maxWidth: 2048, imageQuality: 85);
        files = one == null ? const [] : [one];
      } else {
        files = (await picker.pickMultiImage(limit: remaining, maxWidth: 2048, imageQuality: 85)).take(remaining).toList();
      }
      if (files.isEmpty) return;
      final urls = await ref.read(apiClientProvider).uploadImages(files, folder: 'journal');
      if (mounted) setState(() => _photos = [..._photos, ...urls].take(maxJournalPhotos).toList());
    } catch (e) {
      toast(errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        toast('Location services are turned off', error: true);
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        toast('Location permission was denied', error: true);
        return;
      }
      if (permission == LocationPermission.deniedForever) {
        toast('Location is blocked - allow it in the system settings', error: true);
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 12)),
      );
      if (mounted) {
        setState(() {
          _lat = roundCoord(pos.latitude);
          _lng = roundCoord(pos.longitude);
        });
      }
    } catch (_) {
      toast('Could not get your location', error: true);
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final user = ref.read(authProvider).user;
    if (user == null) return;
    setState(() => _saving = true);
    try {
      final payload = journalPayload(
        title: _title.text,
        body: _body.text,
        date: _date,
        mood: _mood,
        placeId: _placeId,
        lat: _lat,
        lng: _lng,
        photos: _photos,
      );
      final sync = ref.read(syncProvider.notifier);
      final initial = widget.initial;
      if (initial == null) {
        await sync.createDoc(
          Entity.journal,
          widget.trip.id,
          {
            '_id': objectId(),
            'trip': widget.trip.id,
            'author': {'_id': user.id, 'name': user.name, 'avatarUrl': user.avatarUrl},
            ...payload,
          },
          payload,
        );
      } else {
        await sync.updateDoc(Entity.journal, widget.trip.id, initial.id, payload);
      }
      toast('Journal entry saved');
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      toast(errorMessage(e), error: true);
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    final busy = _saving || _uploading || _enhancing;
    final aiHint = ref.watch(journalAiHintProvider);
    return Form(
      key: _formKey,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FieldBox(
          label: 'Date',
          child: OutlinedButton.icon(
            onPressed: busy ? null : _chooseDate,
            icon: const Icon(Icons.calendar_today_outlined, size: 18),
            label: Align(alignment: Alignment.centerLeft, child: Text(formatDate(utcDay(_date)))),
          ),
        ),
        const SizedBox(height: 14),
        FieldBox(
          label: 'Place (optional)',
          child: DropdownButtonFormField<String?>(
            initialValue: _placeId,
            isExpanded: true,
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('No place')),
              for (final p in widget.places) DropdownMenuItem<String?>(value: p.id, child: Text(p.name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: busy ? null : (v) => setState(() => _placeId = v),
          ),
        ),
        const SizedBox(height: 14),
        FieldBox(
          label: 'Title (optional)',
          child: TextFormField(controller: _title, maxLength: 120, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(counterText: '')),
        ),
        const SizedBox(height: 14),
        FieldBox(
          label: 'Your day',
          child: TextFormField(
            controller: _body,
            minLines: 5,
            maxLines: 10,
            maxLength: 10000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(counterText: ''),
            validator: (v) => validateJournalBody(v ?? ''),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            OutlinedButton.icon(
              onPressed: (busy || aiHint != null || !_hasBody) ? null : _enhance,
              icon: _enhancing
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome, size: 18),
              label: Text(_enhancing ? 'Improving...' : 'Improve with AI'),
            ),
            if (aiHint != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(aiHint, style: const TextStyle(color: muted, fontSize: 12))),
          ]),
        ),
        const SizedBox(height: 14),
        FieldBox(
          label: 'Mood',
          hint: _moodTouched ? null : 'Mood follows your words - tap one to set it yourself',
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final m in moods)
              ChoiceChip(
                showCheckmark: false,
                selected: _mood == m.value,
                label: Text('${m.emoji} ${m.label}', style: TextStyle(color: _mood == m.value ? Colors.white : ink)),
                onSelected: busy
                    ? null
                    : (_) => setState(() {
                          _mood = m.value;
                          _moodTouched = true;
                        }),
              ),
          ]),
        ),
        const SizedBox(height: 14),
        FieldBox(
          label: 'Location (optional)',
          child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            OutlinedButton.icon(
              onPressed: (_locating || busy) ? null : _locate,
              icon: _locating
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.my_location, size: 18),
              label: Text(_lat != null ? 'Update my location' : 'Use my location'),
            ),
            if (_lat != null && _lng != null) ...[
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.place_outlined, size: 16, color: muted),
                const SizedBox(width: 4),
                Text(coordsLabel(_lat!, _lng!), style: const TextStyle(color: muted, fontSize: 12)),
              ]),
              IconButton(
                tooltip: 'Clear location',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() {
                  _lat = null;
                  _lng = null;
                }),
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        FieldBox(
          label: 'Photos (${_photos.length}/$maxJournalPhotos)',
          hint: online ? null : 'Photos need a connection - you can still save the entry without them.',
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final url in _photos) _PhotoThumb(url: url, onRemove: busy ? null : () => setState(() => _photos = _photos.where((u) => u != url).toList())),
            if (_photos.length < maxJournalPhotos)
              InkWell(
                onTap: (busy || !online) ? null : _addPhotos,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(border: Border.all(color: line), borderRadius: BorderRadius.circular(10)),
                  child: _uploading
                      ? const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                      : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Icon(Icons.add_photo_alternate_outlined, color: online ? brand : muted),
                          Text('Add', style: TextStyle(fontSize: 12, color: online ? brand : muted)),
                        ]),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 20),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: busy ? null : _save,
            child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Save entry'),
          ),
        ]),
      ]),
    );
  }
}

class _PhotoThumb extends StatelessWidget {
  const _PhotoThumb({required this.url, this.onRemove});

  final String url;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 80,
        height: 80,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: NetImage(url, width: 200, height: 200, radius: 10)),
          Positioned(
            top: -6,
            right: -6,
            child: Material(
              color: Colors.white,
              shape: const CircleBorder(side: BorderSide(color: line)),
              elevation: 1,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onRemove,
                child: Padding(padding: const EdgeInsets.all(3), child: Icon(Icons.close, size: 16, semanticLabel: 'Remove photo', color: onRemove == null ? muted : ink)),
              ),
            ),
          ),
        ]),
      );
}
