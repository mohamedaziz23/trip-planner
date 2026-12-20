import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/data/data_providers.dart';
import '../../core/db/local_db.dart';
import '../../core/models/trip.dart';
import '../../core/models/trip_docs.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import '../../core/util/object_id.dart';
import '../itinerary/itinerary_logic.dart';
import 'discover_models.dart';

// Destination discovery: flights, places to stay and day-by-day ideas.
//
// These three are ONLINE-ONLY reads: they are suggestions about the outside world, not trip data,
// so nothing is written to the local database and nothing is queued for later. Each answer is kept
// for the session (`ref.keepAlive`) because an AI call is slow and Overpass is a shared free service;
// the Explore tab has a refresh button that invalidates the provider.

/// Which hotels to look for: the trip, how far around the centre, the kind of stay, and the
/// price level. Asking for a price level costs an AI call, so it is only sent when chosen.
typedef HotelQuery = ({String tripId, double radiusKm, String? kind, String? band});

/// A place to stay for each day of a trip, at one price level.
typedef DayStayQuery = ({String tripId, String band});

/// Which flights to look for: the trip and the departure city.
typedef FlightQuery = ({String tripId, String origin});

/// Flight ideas from a departure city. Estimated by the AI, with links to the real booking sites.
final flightsProvider = FutureProvider.family<FlightSuggestions, FlightQuery>((ref, q) async {
  ref.keepAlive();
  final data = await ref
      .read(apiClientProvider)
      .post('/trips/${q.tripId}/discover/flights', body: {'origin': q.origin}, receiveTimeout: const Duration(seconds: 60));
  return FlightSuggestions.fromJson(asMap(data));
});

/// Places to stay around the destination, from OpenStreetMap. No prices: OSM has none.
final hotelsProvider = FutureProvider.family<HotelSuggestions, HotelQuery>((ref, q) async {
  ref.keepAlive();
  final data = await ref.read(apiClientProvider).get('/trips/${q.tripId}/discover/hotels', query: {
    'radiusKm': q.radiusKm,
    if (q.kind != null) 'kind': q.kind,
    if (q.band != null) 'band': q.band,
  });
  return HotelSuggestions.fromJson(asMap(data));
});

/// One place to stay per day, near what is planned that day and in the chosen price band.
final dayStaysProvider = FutureProvider.family<DayStaysResult, DayStayQuery>((ref, q) async {
  ref.keepAlive();
  final data = await ref
      .read(apiClientProvider)
      .post('/trips/${q.tripId}/discover/stays-by-day', body: {'band': q.band}, receiveTimeout: const Duration(seconds: 180));
  return DayStaysResult.fromJson(asMap(data));
});

/// What to do on each day of the trip. Proposals only, added to the itinerary one by one.
final dayIdeasProvider = FutureProvider.family<DayIdeasResult, String>((ref, tripId) async {
  ref.keepAlive();
  final data = await ref.read(apiClientProvider).post('/trips/$tripId/discover/activities', receiveTimeout: const Duration(seconds: 150));
  return DayIdeasResult.fromJson(asMap(data));
});

/// Adds one suggestion to the itinerary of [day], through the usual offline-first write
/// (so it is queued when offline and stays editable like any other place).
Future<void> addIdeaToItinerary(WidgetRef ref, Trip trip, DayIdea idea, int day) async {
  final existing = ref.read(placesProvider(trip.id)).value ?? const <Place>[];
  final payload = <String, dynamic>{
    'name': idea.name,
    'lat': idea.lat,
    'lng': idea.lng,
    'address': idea.address,
    'category': idea.category,
    'day': day,
    'startTime': null,
    'durationMin': idea.durationMin,
    'estimatedCost': idea.estimatedCost,
    'notes': idea.notes,
    'order': nextOrder(groupByDay(existing)[day]),
  };
  await ref
      .read(syncProvider.notifier)
      .createDoc(Entity.places, trip.id, {'_id': objectId(), 'trip': trip.id, ...payload}, payload);
}

/// Adds a place to stay to the itinerary as a `hotel` place, so it shows on the map with the rest.
/// [day] puts it on one day of the trip; null leaves it unscheduled.
Future<void> addHotelToItinerary(WidgetRef ref, Trip trip, HotelSuggestion hotel, {int? day}) async {
  final existing = ref.read(placesProvider(trip.id)).value ?? const <Place>[];
  final payload = <String, dynamic>{
    'name': hotel.name,
    'lat': hotel.lat,
    'lng': hotel.lng,
    'address': hotel.address,
    'category': 'hotel',
    'day': day,
    'startTime': null,
    'durationMin': 0,
    'estimatedCost': 0.0,
    'notes': [
      hotel.kindLabel,
      if (hotel.stars != null) '${hotel.stars} stars',
      if (hotel.pricePerNight != null) 'about ${formatMoney(hotel.pricePerNight!, trip.baseCurrency)} a night (estimated)',
      if (hotel.website.isNotEmpty) hotel.website,
    ].join(' · '),
    'order': nextOrder(groupByDay(existing)[day]),
  };
  await ref
      .read(syncProvider.notifier)
      .createDoc(Entity.places, trip.id, {'_id': objectId(), 'trip': trip.id, ...payload}, payload);
}
