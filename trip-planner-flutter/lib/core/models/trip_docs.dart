import '../util/json.dart';
import 'user.dart';

/// A stop of the itinerary. `day` is 1-based, null = not scheduled yet.
class Place {
  const Place({
    required this.id,
    required this.trip,
    required this.name,
    required this.lat,
    required this.lng,
    this.address = '',
    this.category = 'sight',
    this.day,
    this.startTime,
    this.durationMin = 60,
    this.estimatedCost = 0,
    this.order = 0,
    this.notes = '',
    this.updatedAt,
  });

  final String id;
  final String trip;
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
  final int order;
  final String notes;
  final DateTime? updatedAt;

  factory Place.fromJson(Map<String, dynamic> j) => Place(
        id: str(j['_id']),
        trip: str(j['trip']),
        name: str(j['name']),
        lat: dbl(j['lat']),
        lng: dbl(j['lng']),
        address: str(j['address']),
        category: str(j['category'], 'sight'),
        day: integerOrNull(j['day']),
        startTime: strOrNull(j['startTime']),
        durationMin: integer(j['durationMin'], 60),
        estimatedCost: dbl(j['estimatedCost']),
        order: integer(j['order']),
        notes: str(j['notes']),
        updatedAt: dateOrNull(j['updatedAt']),
      );
}

class Expense {
  const Expense({
    required this.id,
    required this.trip,
    required this.label,
    required this.amount,
    required this.currency,
    required this.amountInBase,
    required this.rateUsed,
    required this.category,
    required this.date,
    required this.paidBy,
    this.receiptUrl,
    this.splitBetween = const [],
    this.pendingConversion = false,
    this.updatedAt,
  });

  final String id;
  final String trip;
  final String label;
  final double amount;
  final String currency;

  /// Amount converted to the trip's base currency.
  final double amountInBase;
  final double rateUsed;
  final String category;
  final DateTime date;
  final UserRef paidBy;
  final String? receiptUrl;

  /// User ids sharing the cost (empty = everybody).
  final List<String> splitBetween;

  /// true while `amountInBase` is an offline estimate waiting for the server's rate.
  final bool pendingConversion;
  final DateTime? updatedAt;

  factory Expense.fromJson(Map<String, dynamic> j) => Expense(
        id: str(j['_id']),
        trip: str(j['trip']),
        label: str(j['label']),
        amount: dbl(j['amount']),
        currency: str(j['currency'], 'EUR'),
        amountInBase: dbl(j['amountInBase']),
        rateUsed: dbl(j['rateUsed'], 1),
        category: str(j['category'], 'other'),
        date: utcDate(j['date']),
        paidBy: UserRef.fromAny(j['paidBy']),
        receiptUrl: strOrNull(j['receiptUrl']),
        splitBetween: strList(j['splitBetween']),
        pendingConversion: boolean(j['pendingConversion']),
        updatedAt: dateOrNull(j['updatedAt']),
      );
}

class ChecklistItem {
  const ChecklistItem({
    required this.id,
    required this.trip,
    required this.label,
    this.quantity = 1,
    this.category = 'other',
    this.isPacked = false,
    this.source = 'manual',
    this.isEdited = false,
  });

  final String id;
  final String trip;
  final String label;
  final int quantity;
  final String category;
  final bool isPacked;

  /// `generated` (by the rule engine) or `manual`
  final String source;
  final bool isEdited;

  factory ChecklistItem.fromJson(Map<String, dynamic> j) => ChecklistItem(
        id: str(j['_id']),
        trip: str(j['trip']),
        label: str(j['label']),
        quantity: integer(j['quantity'], 1),
        category: str(j['category'], 'other'),
        isPacked: boolean(j['isPacked']),
        source: str(j['source'], 'manual'),
        isEdited: boolean(j['isEdited']),
      );
}

class JournalEntry {
  const JournalEntry({
    required this.id,
    required this.trip,
    required this.author,
    required this.title,
    required this.body,
    required this.date,
    this.placeId,
    this.photos = const [],
    this.mood = 'happy',
    this.lat,
    this.lng,
  });

  final String id;
  final String trip;
  final UserRef author;
  final String? placeId;
  final String title;
  final String body;
  final List<String> photos;
  final DateTime date;
  final String mood;
  final double? lat;
  final double? lng;

  factory JournalEntry.fromJson(Map<String, dynamic> j) => JournalEntry(
        id: str(j['_id']),
        trip: str(j['trip']),
        author: UserRef.fromAny(j['author']),
        placeId: strOrNull(j['place']),
        title: str(j['title']),
        body: str(j['body']),
        photos: strList(j['photos']),
        date: utcDate(j['date']),
        mood: str(j['mood'], 'happy'),
        lat: dblOrNull(j['lat']),
        lng: dblOrNull(j['lng']),
      );
}

class RouteLeg {
  const RouteLeg({required this.from, required this.to, required this.distanceKm, required this.driveMin, required this.walkMin});

  final String from;
  final String to;
  final double distanceKm;
  final int driveMin;
  final int walkMin;

  factory RouteLeg.fromJson(Map<String, dynamic> j) => RouteLeg(
        from: str(j['from']),
        to: str(j['to']),
        distanceKm: dbl(j['distanceKm']),
        driveMin: integer(j['driveMin']),
        walkMin: integer(j['walkMin']),
      );
}

/// Response of GET /trips/:id/route?day=N
class DayRoute {
  const DayRoute({required this.day, required this.source, required this.legs, required this.geometry, required this.totalKm, required this.totalDriveMin});

  final int day;

  /// `osrm` (real road route) or `estimate` (straight line)
  final String source;
  final List<RouteLeg> legs;

  /// (lat, lng) pairs ready for a polyline
  final List<(double, double)> geometry;
  final double totalKm;
  final int totalDriveMin;

  factory DayRoute.fromJson(Map<String, dynamic> j) => DayRoute(
        day: integer(j['day']),
        source: str(j['source'], 'estimate'),
        legs: asMapList(j['legs']).map(RouteLeg.fromJson).toList(),
        geometry: (j['geometry'] is List ? j['geometry'] as List : const [])
            .whereType<List>()
            .where((p) => p.length >= 2)
            .map((p) => (dbl(p[0]), dbl(p[1])))
            .toList(),
        totalKm: dbl(j['totalKm']),
        totalDriveMin: integer(j['totalDriveMin']),
      );
}
