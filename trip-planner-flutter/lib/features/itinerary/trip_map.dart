import 'dart:math' as math;

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/trip_docs.dart';
import '../../core/ui/theme.dart';
import '../../core/util/constants.dart';

/// Polyline of one day.
class MapRoute {
  const MapRoute({required this.day, required this.points});

  final int day;
  final List<LatLng> points;
}

/// Ask the map to move to a place. Pass a NEW instance each time (identity is what triggers the move).
class MapFocus {
  MapFocus(this.lat, this.lng, {this.placeId});

  final double lat;
  final double lng;

  /// Also opens the small popup of this place.
  final String? placeId;
}

const _tunisia = LatLng(36.8, 10.18);

/// OpenStreetMap map of the trip: numbered day-coloured markers, day polylines, a draft marker
/// (location being picked) and a popup for the selected place.
/// Counterpart of `trip-planner-web/src/components/map/TripMap.tsx`.
class TripMap extends StatefulWidget {
  const TripMap({
    super.key,
    required this.places,
    this.routes = const [],
    this.draft,
    this.focus,
    this.onPick,
    this.onSelect,
    this.height = 260,
    this.radius = 12,
  });

  /// In display order (by day, then position): the number of a marker is its position inside its day.
  final List<Place> places;
  final List<MapRoute> routes;

  /// Location being picked in a form.
  final LatLng? draft;
  final MapFocus? focus;

  /// A tap on the map picks a location. When set, markers do not react to taps.
  final void Function(double lat, double lng)? onPick;

  /// "Edit" button of the popup of a place.
  final void Function(Place place)? onSelect;

  /// Null = fill the parent.
  final double? height;
  final double radius;

  @override
  State<TripMap> createState() => _TripMapState();
}

class _TripMapState extends State<TripMap> with AutomaticKeepAliveClientMixin {
  final _controller = MapController();
  bool _ready = false;
  String? _selectedId;
  late final MapOptions _options;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.focus?.placeId;
    final focus = widget.focus;
    final pts = _points(widget.places);
    if (focus != null) {
      _options = _buildOptions(LatLng(focus.lat, focus.lng), 14, null);
    } else if (pts.isEmpty) {
      _options = _buildOptions(_tunisia, 4, null);
    } else if (_allSame(pts)) {
      _options = _buildOptions(pts.first, 14, null);
    } else {
      _options = _buildOptions(pts.first, 13, CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.all(40), maxZoom: 15));
    }
  }

  MapOptions _buildOptions(LatLng center, double zoom, CameraFit? fit) => MapOptions(
        initialCenter: center,
        initialZoom: zoom,
        initialCameraFit: fit,
        interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
        onMapReady: () => _ready = true,
        onTap: (_, point) => widget.onPick?.call(_round6(point.latitude), _round6(point.longitude)),
      );

  static double _round6(double v) => (v * 1e6).round() / 1e6;

  static List<LatLng> _points(List<Place> places) => [for (final p in places) LatLng(p.lat, p.lng)];

  static bool _allSame(List<LatLng> pts) => pts.every((p) => p.latitude == pts.first.latitude && p.longitude == pts.first.longitude);

  static String _fitKey(List<Place> places) => places.map((p) => '${p.id}:${p.lat}:${p.lng}').join('|');

  @override
  void didUpdateWidget(TripMap old) {
    super.didUpdateWidget(old);
    final refit = _fitKey(old.places) != _fitKey(widget.places);
    final focus = widget.focus;
    final refocus = focus != null && !identical(focus, old.focus);
    if (refocus && focus.placeId != null) _selectedId = focus.placeId;
    if (!refit && !refocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_ready) return;
      try {
        if (refit) _fit();
        if (refocus) {
          _controller.move(LatLng(focus.lat, focus.lng), math.max(_controller.camera.zoom, 14));
        }
      } catch (_) {
        // the map was disposed or not laid out yet
      }
    });
  }

  /// Fits the camera to the visible places (one place: zoom 14; none: Tunisia).
  void _fit() {
    final pts = _points(widget.places);
    if (pts.isEmpty) {
      _controller.move(_tunisia, 4);
    } else if (_allSame(pts)) {
      _controller.move(pts.first, 14);
    } else {
      _controller.fitCamera(CameraFit.coordinates(coordinates: pts, padding: const EdgeInsets.all(40), maxZoom: 15));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _badge(String label, Color color, {double size = 30, bool selected = false}) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: selected ? ink : Colors.white, width: 2.5),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 4, offset: Offset(0, 1))],
        ),
        child: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13, height: 1)),
      );

  List<Marker> _markers() {
    final counters = <int?, int>{};
    final tappable = widget.onPick == null;
    final markers = <Marker>[];
    for (final p in widget.places) {
      final n = (counters[p.day] ?? 0) + 1;
      counters[p.day] = n;
      Widget child = _badge(p.day == null ? '•' : '$n', dayColor(p.day), selected: p.id == _selectedId);
      if (tappable) {
        child = Semantics(
          button: true,
          label: p.name,
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => setState(() => _selectedId = p.id), child: child),
        );
      } else {
        child = IgnorePointer(child: child);
      }
      markers.add(Marker(key: ValueKey('place-${p.id}'), point: LatLng(p.lat, p.lng), width: 34, height: 34, child: child));
    }
    final draft = widget.draft;
    if (draft != null) {
      markers.add(Marker(point: draft, width: 30, height: 30, child: IgnorePointer(child: _badge('+', ink, size: 26))));
    }
    return markers;
  }

  Place? get _selected {
    final id = _selectedId;
    if (id == null) return null;
    for (final p in widget.places) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final selected = widget.onPick == null ? _selected : null;
    final map = ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: Stack(children: [
        Positioned.fill(
          child: FlutterMap(
            mapController: _controller,
            options: _options,
            children: [
              TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.tripplanner.trip_planner'),
              PolylineLayer(polylines: [
                for (final r in widget.routes)
                  if (r.points.length >= 2) Polyline(points: r.points, strokeWidth: 4, color: dayColor(r.day).withValues(alpha: 0.8)),
              ]),
              MarkerLayer(markers: _markers()),
              SimpleAttributionLayer.singleLink(
                text: '© OpenStreetMap contributors',
                backgroundColor: Colors.white.withValues(alpha: 0.8),
                foregroundColor: ink,
                onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright'), mode: LaunchMode.externalApplication).catchError((_) => false),
              ),
            ],
          ),
        ),
        if (selected != null)
          Positioned(
            left: 8,
            top: 8,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: _Popup(
                place: selected,
                onEdit: widget.onSelect == null ? null : () => widget.onSelect!(selected),
                onClose: () => setState(() => _selectedId = null),
              ),
            ),
          ),
      ]),
    );
    final h = widget.height;
    return h == null ? map : SizedBox(height: h, child: map);
  }
}

class _Popup extends StatelessWidget {
  const _Popup({required this.place, required this.onEdit, required this.onClose});

  final Place place;
  final VoidCallback? onEdit;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final sub = [place.day == null ? 'Not scheduled' : 'Day ${place.day}', if (place.startTime != null) place.startTime!].join(' · ');
    return Material(
      elevation: 3,
      color: Colors.white,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: muted, fontSize: 12)),
            ]),
          ),
          if (onEdit != null) IconButton(onPressed: onEdit, tooltip: 'Edit place', visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit_outlined, size: 20)),
          IconButton(onPressed: onClose, tooltip: 'Close', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 20)),
        ]),
      ),
    );
  }
}
