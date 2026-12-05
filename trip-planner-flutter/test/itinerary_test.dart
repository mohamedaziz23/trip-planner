import 'package:flutter_test/flutter_test.dart';
import 'package:trip_planner/core/models/trip_docs.dart';
import 'package:trip_planner/features/itinerary/itinerary_logic.dart';

Place place(String id, double lat, double lng, {int? day = 1, int order = 0, int durationMin = 60}) =>
    Place(id: id, trip: 't1', name: 'Place $id', lat: lat, lng: lng, day: day, order: order, durationMin: durationMin);

RouteLeg leg(String from, String to, {double km = 1, int drive = 5, int walk = 12}) => RouteLeg(from: from, to: to, distanceKm: km, driveMin: drive, walkMin: walk);

DayRoute route(List<RouteLeg> legs, {String source = 'osrm', List<(double, double)> geometry = const [(1, 1), (2, 2)]}) =>
    DayRoute(day: 1, source: source, legs: legs, geometry: geometry, totalKm: 0, totalDriveMin: 0);

void main() {
  group('haversine and estimates', () {
    test('Lisbon - Porto is about 275 km', () {
      final km = haversineKm(38.7223, -9.1393, 41.1579, -8.6291);
      expect(km, inInclusiveRange(270, 280));
    });

    test('same point is 0 and distance is symmetric', () {
      expect(haversineKm(36.8, 10.18, 36.8, 10.18), 0);
      expect(haversineKm(36.8, 10.18, 35.7, 10.8), closeTo(haversineKm(35.7, 10.8, 36.8, 10.18), 1e-9));
    });

    test('estimate leg: drive 1.3x at 40 km/h, walk 1.25x at 4.5 km/h', () {
      // ~1 degree of latitude = ~111.19 km
      final a = place('a', 0, 0);
      final b = place('b', 1, 0);
      final l = estimateLeg(a, b);
      final km = haversineKm(0, 0, 1, 0);
      expect(l.from, 'a');
      expect(l.to, 'b');
      expect(l.distanceKm, closeTo(km * 1.3, 0.06));
      expect(l.driveMin, (km * 1.3 / 40 * 60).round());
      expect(l.walkMin, (km * 1.25 / 4.5 * 60).round());
    });

    test('estimateLegs gives n-1 legs, none for 0 or 1 stop', () {
      expect(estimateLegs([]), isEmpty);
      expect(estimateLegs([place('a', 0, 0)]), isEmpty);
      final legs = estimateLegs([place('a', 0, 0), place('b', 0, 0.1), place('c', 0, 0.2)]);
      expect(legs.map((l) => '${l.from}>${l.to}'), ['a>b', 'b>c']);
    });

    test('formatKm drops a trailing .0', () {
      expect(formatKm(4), '4');
      expect(formatKm(3.9), '3.9');
      expect(formatKm(12.04), '12');
    });
  });

  group('route freshness', () {
    final a = place('a', 0, 0), b = place('b', 0, 1), c = place('c', 0, 2);

    test('fresh when legs follow the ordered stops', () {
      expect(isRouteFresh(route([leg('a', 'b'), leg('b', 'c')]), [a, b, c]), isTrue);
    });

    test('stale when order, count or ids differ, or when there is no route', () {
      final r = route([leg('a', 'b'), leg('b', 'c')]);
      expect(isRouteFresh(r, [b, a, c]), isFalse);
      expect(isRouteFresh(r, [a, b]), isFalse);
      expect(isRouteFresh(r, [a, b, c, place('d', 0, 3)]), isFalse);
      expect(isRouteFresh(null, [a, b]), isFalse);
      expect(isRouteFresh(route([]), [a]), isFalse);
    });

    test('legsFor uses the route when fresh, an estimate otherwise', () {
      final fresh = legsFor(route([leg('a', 'b', drive: 99)]), [a, b]);
      expect(fresh.estimated, isFalse);
      expect(fresh.legs.single.driveMin, 99);

      final stale = legsFor(route([leg('a', 'b', drive: 99)]), [b, a]);
      expect(stale.estimated, isTrue);
      expect(stale.legs.single.driveMin, isNot(99));

      expect(legsFor(route([leg('a', 'b')], source: 'estimate'), [a, b]).estimated, isTrue);
      expect(legsFor(null, [a, b]).estimated, isTrue);
    });

    test('routeGeometry: road geometry when fresh, straight line otherwise', () {
      expect(routeGeometry(route([leg('a', 'b')], geometry: [(5, 5), (6, 6), (7, 7)]), [a, b]), [(5.0, 5.0), (6.0, 6.0), (7.0, 7.0)]);
      expect(routeGeometry(null, [a, b]), [(0.0, 0.0), (0.0, 1.0)]);
      expect(routeGeometry(route([leg('a', 'b')], geometry: const []), [a, b]), [(0.0, 0.0), (0.0, 1.0)]);
    });

    test('day total = durations + the quickest way of each leg', () {
      final total = dayTotalMinutes([a, b], [leg('a', 'b', drive: 5, walk: 12)]);
      expect(total, 60 + 60 + 5);
      expect(dayTotalMinutes([a, b], [leg('a', 'b', drive: 30, walk: 12)]), 132);
      expect(dayTotalMinutes([], []), 0);
    });

    test('routeKey changes with order and coordinates, ignores single stops and unscheduled', () {
      final base = groupByDay([place('a', 0, 0, order: 0), place('b', 0, 1, order: 1), place('x', 5, 5, day: null)]);
      final reordered = groupByDay([place('a', 0, 0, order: 1), place('b', 0, 1, order: 0), place('x', 5, 5, day: null)]);
      final moved = groupByDay([place('a', 0, 0.5, order: 0), place('b', 0, 1, order: 1)]);
      expect(routeKey(base), isNot(routeKey(reordered)));
      expect(routeKey(base), isNot(routeKey(moved)));
      expect(routeKey(groupByDay([place('a', 0, 0)])), '');
    });
  });

  group('grouping and order', () {
    test('groupByDay sorts by order and orderedPlaces puts unscheduled last', () {
      final byDay = groupByDay([
        place('u', 0, 0, day: null),
        place('d2', 0, 0, day: 2),
        place('b', 0, 0, order: 1),
        place('a', 0, 0, order: 0),
      ]);
      expect(byDay[1]!.map((p) => p.id), ['a', 'b']);
      expect(orderedPlaces(byDay).map((p) => p.id), ['a', 'b', 'd2', 'u']);
    });

    test('matchesFilter', () {
      expect(matchesFilter(kFilterAll, null), isTrue);
      expect(matchesFilter(kFilterAll, 3), isTrue);
      expect(matchesFilter(kFilterUnscheduled, null), isTrue);
      expect(matchesFilter(kFilterUnscheduled, 1), isFalse);
      expect(matchesFilter(2, 2), isTrue);
      expect(matchesFilter(2, 1), isFalse);
      expect(matchesFilter(2, null), isFalse);
    });

    test('nextOrder = number of places of the day (no collision after a gap)', () {
      expect(nextOrder(null), 0);
      expect(nextOrder([]), 0);
      expect(nextOrder([place('a', 0, 0, order: 0), place('b', 0, 0, order: 1)]), 2);
      expect(nextOrder([place('a', 0, 0, order: 0), place('b', 0, 0, order: 2)]), 3);
    });

    test('reorderChanges updates only the places whose index changed', () {
      final list = [place('a', 0, 0, order: 0), place('b', 0, 0, order: 1), place('c', 0, 0, order: 2), place('d', 0, 0, order: 3)];
      // move d to the front
      expect(reorderChanges(list, 3, 0), {'d': 0, 'a': 1, 'b': 2, 'c': 3});
      // swap two neighbours: only those change
      expect(reorderChanges(list, 1, 2), {'b': 2, 'c': 1});
      // dropped where it was: nothing to write
      expect(reorderChanges(list, 2, 2), isEmpty);
      // move a to the end
      expect(reorderChanges(list, 0, 3), {'b': 0, 'c': 1, 'd': 2, 'a': 3});
    });

    test('reorderChanges also repairs a day whose orders had gaps', () {
      final list = [place('a', 0, 0, order: 0), place('b', 0, 0, order: 5)];
      expect(reorderChanges(list, 0, 0), {'b': 1});
    });
  });

  group('form values', () {
    test('coordinate parsing accepts a decimal comma', () {
      expect(parseCoordinate('36,8'), 36.8);
      expect(parseCoordinate(' -9.13 '), -9.13);
      expect(parseCoordinate('abc'), isNull);
      expect(parseCoordinate(''), isNull);
      expect(parseCoordinate('NaN'), isNull);
    });

    test('latitude / longitude validation', () {
      expect(validateLatitude('36.8'), isNull);
      expect(validateLatitude('90'), isNull);
      expect(validateLatitude('90.1'), isNotNull);
      expect(validateLatitude('-91'), isNotNull);
      expect(validateLatitude(''), 'Required');
      expect(validateLatitude('x'), isNotNull);
      expect(validateLongitude('180'), isNull);
      expect(validateLongitude('-180'), isNull);
      expect(validateLongitude('180.5'), isNotNull);
      expect(validateLongitude(null), 'Required');
    });

    test('PlaceValues payload has the API fields', () {
      const v = PlaceValues(name: 'Tour Eiffel', lat: 48.85, lng: 2.29, day: 2, startTime: '09:30', durationMin: 90, estimatedCost: 12.5);
      expect(v.toPayload(), {
        'name': 'Tour Eiffel',
        'lat': 48.85,
        'lng': 2.29,
        'address': '',
        'category': 'sight',
        'day': 2,
        'startTime': '09:30',
        'durationMin': 90,
        'estimatedCost': 12.5,
        'notes': '',
      });
    });

    test('a created document can be rendered at once by Place.fromJson', () {
      final payload = const PlaceValues(name: 'Medina', lat: 36.8, lng: 10.17, day: 1).toPayload();
      final p = Place.fromJson({'_id': 'abc', 'trip': 't1', ...payload, 'order': 3});
      expect(p.id, 'abc');
      expect(p.day, 1);
      expect(p.order, 3);
      expect(p.startTime, isNull);
      expect(p.lat, 36.8);
    });

    test('time helpers', () {
      expect(formatHm(9, 5), '09:05');
      expect(parseHm('09:05'), (9, 5));
      expect(parseHm('24:00'), isNull);
      expect(parseHm(null), isNull);
    });
  });
}
