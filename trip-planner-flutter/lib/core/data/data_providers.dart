import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/api_exception.dart';
import '../db/local_db.dart';
import '../models/trip.dart';
import '../models/trip_docs.dart';
import '../sync/sync_engine.dart';

// Live views of the local database (what the UI reads, online or not).
// Counterpart of `trip-planner-web/src/lib/hooks.ts`.

/// Is the API reachable? Re-evaluated providers use it to pull again when the connection comes back.
final onlineProvider = Provider<bool>((ref) => ref.watch(syncProvider.select((s) => s.online)));

/// Every trip of the user, most recent first.
final tripsProvider = StreamProvider<List<Trip>>(
  (ref) => LocalDb.watchList(Entity.trips).map((docs) => docs.map(Trip.fromJson).toList()..sort((a, b) => b.startDate.compareTo(a.startDate))),
);

final tripProvider = StreamProvider.family<Trip?, String>(
  (ref, tripId) => LocalDb.watchOne(Entity.trips, tripId).map((doc) => doc == null ? null : Trip.fromJson(doc)),
);

/// Places of a trip ordered by day (unscheduled last), then by position in the day.
final placesProvider = StreamProvider.family<List<Place>, String>(
  (ref, tripId) => LocalDb.watchList(Entity.places, tripId: tripId).map(
    (docs) => docs.map(Place.fromJson).toList()..sort((a, b) => ((a.day ?? 999) - (b.day ?? 999)) != 0 ? (a.day ?? 999) - (b.day ?? 999) : a.order - b.order),
  ),
);

/// Expenses of a trip, most recent first.
final expensesProvider = StreamProvider.family<List<Expense>, String>(
  (ref, tripId) => LocalDb.watchList(Entity.expenses, tripId: tripId).map((docs) => docs.map(Expense.fromJson).toList()..sort((a, b) => b.date.compareTo(a.date))),
);

final checklistProvider = StreamProvider.family<List<ChecklistItem>, String>(
  (ref, tripId) => LocalDb.watchList(Entity.checklist, tripId: tripId).map((docs) => docs.map(ChecklistItem.fromJson).toList()),
);

/// Journal entries of a trip, most recent first.
final journalProvider = StreamProvider.family<List<JournalEntry>, String>(
  (ref, tripId) => LocalDb.watchList(Entity.journal, tripId: tripId).map((docs) => docs.map(JournalEntry.fromJson).toList()..sort((a, b) => b.date.compareTo(a.date))),
);

/// Number of unsynced writes (of one trip, or of everything when `tripId` is null).
final pendingCountProvider = StreamProvider.family<int, String?>((ref, tripId) => LocalDb.watchPendingCount(tripId: tripId));

enum TripLoadState { loading, idle, offline, notFound, error }

/// Pulls a trip (with its places, expenses, checklist, journal) into the local database.
/// Runs again when the connection comes back. The UI keeps reading the local copy.
final tripLoadProvider = FutureProvider.family<TripLoadState, String>((ref, tripId) async {
  ref.watch(onlineProvider);
  try {
    await ref.read(syncProvider.notifier).pullTrip(tripId);
    return TripLoadState.idle;
  } on NetworkException {
    return TripLoadState.offline;
  } on ApiException catch (e) {
    return (e.status == 404 || e.status == 403) ? TripLoadState.notFound : TripLoadState.error;
  }
});
