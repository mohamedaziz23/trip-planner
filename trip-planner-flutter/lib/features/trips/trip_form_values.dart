import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/auth_controller.dart';
import '../../core/db/local_db.dart';
import '../../core/models/trip.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import '../../core/util/object_id.dart';

/// What the trip form (and the AI assistant) produces: the fields of POST/PATCH /trips.
class TripFormValues {
  const TripFormValues({
    required this.title,
    required this.destination,
    required this.country,
    required this.startDate,
    required this.endDate,
    required this.budget,
    required this.baseCurrency,
    required this.preferences,
  });

  final String title;
  final String destination;
  final String country;
  final DateTime startDate;
  final DateTime endDate;
  final double budget;
  final String baseCurrency;
  final TripPreferences preferences;

  factory TripFormValues.fromTrip(Trip t) => TripFormValues(
        title: t.title,
        destination: t.destination,
        country: t.country,
        startDate: t.startDate,
        endDate: t.endDate,
        budget: t.budget,
        baseCurrency: t.baseCurrency,
        preferences: t.preferences,
      );

  /// The `trip` object returned by POST /ai/trip-assistant (dates as yyyy-MM-dd).
  factory TripFormValues.fromAssistant(Map<String, dynamic> j) => TripFormValues(
        title: str(j['title']),
        destination: str(j['destination']),
        country: str(j['country']),
        startDate: parseDateInput(str(j['startDate'])),
        endDate: parseDateInput(str(j['endDate'])),
        budget: dbl(j['budget']),
        baseCurrency: str(j['baseCurrency'], 'EUR'),
        preferences: TripPreferences.fromJson(asMap(j['preferences'])),
      );

  /// Body of POST /trips and PATCH /trips/:id.
  Map<String, dynamic> toPayload() => {
        'title': title.trim(),
        'destination': destination.trim(),
        'country': country,
        'startDate': startDate.toUtc().toIso8601String(),
        'endDate': endDate.toUtc().toIso8601String(),
        'budget': budget,
        'baseCurrency': baseCurrency,
        'preferences': preferences.toJson(),
      };
}

/// Creates a trip offline-first (local copy now, API call queued) and returns its id.
/// The server generates the packing checklist when it receives the trip.
Future<String> createTripLocally(WidgetRef ref, TripFormValues values) async {
  final user = ref.read(authProvider).user!;
  final id = objectId();
  final payload = values.toPayload();
  final now = DateTime.now().toUtc().toIso8601String();
  final doc = <String, dynamic>{
    '_id': id,
    ...payload,
    'coverUrl': null,
    'owner': user.id,
    'members': [
      {
        'user': {'_id': user.id, 'name': user.name, 'email': user.email, 'avatarUrl': user.avatarUrl},
        'role': 'owner',
        'joinedAt': now,
      },
    ],
    'createdAt': now,
    'updatedAt': now,
  };
  await ref.read(syncProvider.notifier).createDoc(Entity.trips, id, doc, payload);
  return id;
}
