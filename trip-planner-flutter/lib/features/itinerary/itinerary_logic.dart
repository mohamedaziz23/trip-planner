import 'dart:math' as math;

import '../../core/models/trip_docs.dart';

// Pure logic of the itinerary (no Flutter, no network): travel estimates, route freshness,
// grouping by day and order recomputation. Counterpart of the helpers of
// `trip-planner-web/src/app/trips/[id]/itinerary/page.tsx` and `route.service.ts`.

/// Day filter values: a positive number is a day, [kFilterAll] / [kFilterUnscheduled] are the others.
const int kFilterAll = -1;
const int kFilterUnscheduled = 0;

/// Does a place of `day` (null = not scheduled) pass the filter?
bool matchesFilter(int filter, int? day) {
  if (filter == kFilterAll) return true;
  if (filter == kFilterUnscheduled) return day == null;
  return day == filter;
}

/// Great-circle distance in km.
double haversineKm(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final s = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLng / 2), 2);
  return 2 * r * math.asin(math.sqrt(s.toDouble()));
}

/// JS-like `Math.round` (half rounds up), so values match the PWA / API.
int roundHalfUp(double v) => (v + 0.5).floor();

/// Straight-line estimate between two consecutive stops (same rules as the API fallback):
/// drive = 1.3x the distance at 40 km/h, walk = 1.25x the distance at 4.5 km/h.
RouteLeg estimateLeg(Place a, Place b) {
  final km = haversineKm(a.lat, a.lng, b.lat, b.lng);
  return RouteLeg(
    from: a.id,
    to: b.id,
    distanceKm: roundHalfUp(km * 13) / 10,
    driveMin: roundHalfUp(km * 1.3 / 40 * 60),
    walkMin: roundHalfUp(km * 1.25 / 4.5 * 60),
  );
}

List<RouteLeg> estimateLegs(List<Place> stops) => [for (var i = 1; i < stops.length; i++) estimateLeg(stops[i - 1], stops[i])];

/// A fetched route is only valid when its legs follow exactly the current ordered stops.
bool isRouteFresh(DayRoute? route, List<Place> stops) {
  if (route == null || stops.length < 2) return false;
  if (route.legs.length != stops.length - 1) return false;
  for (var i = 0; i < route.legs.length; i++) {
    if (route.legs[i].from != stops[i].id || route.legs[i].to != stops[i + 1].id) return false;
  }
  return true;
}

/// Legs to display between the stops of a day, and whether they are estimates.
class DayLegs {
  const DayLegs(this.legs, this.estimated);
  final List<RouteLeg> legs;
  final bool estimated;
}

DayLegs legsFor(DayRoute? route, List<Place> stops) {
  if (isRouteFresh(route, stops)) return DayLegs(route!.legs, route.source == 'estimate');
  return DayLegs(estimateLegs(stops), true);
}

/// Points of the polyline of a day: the road geometry when the route is fresh, otherwise the stops.
List<(double, double)> routeGeometry(DayRoute? route, List<Place> stops) {
  if (isRouteFresh(route, stops) && route!.geometry.length >= 2) return route.geometry;
  return [for (final p in stops) (p.lat, p.lng)];
}

/// Approximate time of a day: stay durations + the quickest way (walk or drive) of each leg.
int dayTotalMinutes(List<Place> stops, List<RouteLeg> legs) {
  final stay = stops.fold<int>(0, (sum, p) => sum + p.durationMin);
  final travel = legs.fold<int>(0, (sum, l) => sum + math.min(l.walkMin, l.driveMin));
  return stay + travel;
}

/// "4" / "3.9" (no trailing ".0"), like a JS number.
String formatKm(double km) {
  final rounded = (km * 10).round() / 10;
  return rounded == rounded.roundToDouble() ? rounded.toStringAsFixed(0) : rounded.toStringAsFixed(1);
}

/// Places grouped by day (key null = not scheduled), each group sorted by `order`.
Map<int?, List<Place>> groupByDay(Iterable<Place> places) {
  final map = <int?, List<Place>>{};
  for (final p in places) {
    (map[p.day] ??= []).add(p);
  }
  for (final list in map.values) {
    list.sort((a, b) => a.order != b.order ? a.order.compareTo(b.order) : a.id.compareTo(b.id));
  }
  return map;
}

/// All places in display order: day 1, 2, ... then unscheduled; each day by `order`.
List<Place> orderedPlaces(Map<int?, List<Place>> byDay) {
  final days = byDay.keys.whereType<int>().toList()..sort();
  return [for (final d in days) ...byDay[d]!, ...?byDay[null]];
}

/// Position of a new place appended to a day: the number of places already there
/// (never below the highest existing order + 1, so a gap left by a deletion cannot make two places collide).
int nextOrder(List<Place>? dayPlaces) {
  if (dayPlaces == null || dayPlaces.isEmpty) return 0;
  final maxOrder = dayPlaces.fold<int>(-1, (m, p) => math.max(m, p.order));
  return math.max(dayPlaces.length, maxOrder + 1);
}

/// New `order` of the places whose position changed after moving the item at [oldIndex] to
/// [newIndex] (final index, after the removal). Only changed places are returned (id -> order).
Map<String, int> reorderChanges(List<Place> dayPlaces, int oldIndex, int newIndex) {
  if (oldIndex < 0 || oldIndex >= dayPlaces.length) return {};
  final next = [...dayPlaces];
  final moved = next.removeAt(oldIndex);
  next.insert(newIndex.clamp(0, next.length), moved);
  return {
    for (var i = 0; i < next.length; i++)
      if (next[i].order != i) next[i].id: i,
  };
}

/// Key that changes when the route of a day must be fetched again (stops, order or coordinates).
String routeKey(Map<int?, List<Place>> byDay) {
  final days = byDay.keys.whereType<int>().where((d) => byDay[d]!.length > 1).toList()..sort();
  return days.map((d) => '$d:${byDay[d]!.map((p) => '${p.id}@${p.lat},${p.lng}').join(';')}').join('|');
}

// ---------------------------------------------------------------- form values

/// Parses a coordinate typed by the user ("36.8", "36,8"). Null when it is not a finite number.
double? parseCoordinate(String? text) {
  final t = (text ?? '').trim().replaceAll(',', '.');
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  return v != null && v.isFinite ? v : null;
}

String? validateLatitude(String? text) {
  if ((text ?? '').trim().isEmpty) return 'Required';
  final v = parseCoordinate(text);
  if (v == null) return 'Not a number';
  if (v < -90 || v > 90) return 'Between -90 and 90';
  return null;
}

String? validateLongitude(String? text) {
  if ((text ?? '').trim().isEmpty) return 'Required';
  final v = parseCoordinate(text);
  if (v == null) return 'Not a number';
  if (v < -180 || v > 180) return 'Between -180 and 180';
  return null;
}

/// What the place form produces; [toPayload] is the exact body the API accepts.
class PlaceValues {
  const PlaceValues({
    required this.name,
    required this.lat,
    required this.lng,
    this.address = '',
    this.category = 'sight',
    this.day,
    this.startTime,
    this.durationMin = 60,
    this.estimatedCost = 0,
    this.notes = '',
  });

  final String name;
  final double lat;
  final double lng;
  final String address;
  final String category;
  final int? day;

  /// "HH:mm"
  final String? startTime;
  final int durationMin;
  final double estimatedCost;
  final String notes;

  Map<String, dynamic> toPayload() => {
        'name': name,
        'lat': lat,
        'lng': lng,
        'address': address,
        'category': category,
        'day': day,
        'startTime': startTime,
        'durationMin': durationMin,
        'estimatedCost': estimatedCost,
        'notes': notes,
      };
}

/// "HH:mm" of a time of day.
String formatHm(int hour, int minute) => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

/// (hour, minute) of an "HH:mm" string, null when malformed.
(int, int)? parseHm(String? value) {
  final m = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(value ?? '');
  return m == null ? null : (int.parse(m.group(1)!), int.parse(m.group(2)!));
}
