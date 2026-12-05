import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/trip_docs.dart';
import '../../core/ui/theme.dart';
import 'trip_map.dart';

/// Full-screen map where a tap sets the location of a place. Pops with the chosen [LatLng].
class MapPickerPage extends StatefulWidget {
  const MapPickerPage({super.key, this.initial, this.existing = const []});

  final LatLng? initial;

  /// Other places of the trip, shown for context.
  final List<Place> existing;

  @override
  State<MapPickerPage> createState() => _MapPickerPageState();
}

class _MapPickerPageState extends State<MapPickerPage> {
  LatLng? _draft;
  late final MapFocus? _focus;

  @override
  void initState() {
    super.initState();
    _draft = widget.initial;
    final i = widget.initial;
    _focus = i == null ? null : MapFocus(i.latitude, i.longitude);
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    return Scaffold(
      appBar: AppBar(title: const Text('Pick on map'), leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Cancel', onPressed: () => Navigator.of(context).pop())),
      body: Column(children: [
        Expanded(
          child: TripMap(
            places: widget.existing,
            draft: draft,
            focus: _focus,
            height: null,
            radius: 0,
            onPick: (lat, lng) => setState(() => _draft = LatLng(lat, lng)),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(
                child: Text(
                  draft == null ? 'Tap the map to place the marker' : 'Location: ${draft.latitude.toStringAsFixed(5)}, ${draft.longitude.toStringAsFixed(5)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: muted, fontSize: 13),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: draft == null ? null : () => Navigator.of(context).pop(draft),
                icon: const Icon(Icons.check),
                label: const Text('Use this location'),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
