import '../util/format.dart';
import '../util/json.dart';
import 'user.dart';

class TripMember {
  const TripMember({required this.user, required this.role, this.joinedAt});

  final UserRef user;

  /// `owner` or `editor`
  final String role;
  final DateTime? joinedAt;

  bool get isOwner => role == 'owner';

  factory TripMember.fromJson(Map<String, dynamic> j) =>
      TripMember(user: UserRef.fromAny(j['user']), role: str(j['role'], 'editor'), joinedAt: dateOrNull(j['joinedAt']));
}

class TripPreferences {
  const TripPreferences({
    this.tripType = 'city break',
    this.activities = const [],
    this.accommodation = 'hotel',
    this.transport = 'plane',
    this.adults = 1,
    this.children = 0,
    this.infants = 0,
    this.specialNeeds = const [],
  });

  final String tripType;
  final List<String> activities;
  final String accommodation;
  final String transport;
  final int adults;
  final int children;
  final int infants;
  final List<String> specialNeeds;

  factory TripPreferences.fromJson(Map<String, dynamic> j) {
    final t = asMap(j['travellers']);
    return TripPreferences(
      tripType: str(j['tripType'], 'city break'),
      activities: strList(j['activities']),
      accommodation: str(j['accommodation'], 'hotel'),
      transport: str(j['transport'], 'plane'),
      adults: integer(t['adults'], 1),
      children: integer(t['children']),
      infants: integer(t['infants']),
      specialNeeds: strList(j['specialNeeds']),
    );
  }

  /// Same shape as the API (`preferences` of POST/PATCH /trips).
  Map<String, dynamic> toJson() => {
        'tripType': tripType,
        'activities': activities,
        'accommodation': accommodation,
        'transport': transport,
        'travellers': {'adults': adults, 'children': children, 'infants': infants},
        'specialNeeds': specialNeeds,
      };
}

class Trip {
  const Trip({
    required this.id,
    required this.title,
    required this.destination,
    required this.country,
    required this.startDate,
    required this.endDate,
    required this.budget,
    required this.baseCurrency,
    required this.owner,
    required this.members,
    required this.preferences,
    this.coverUrl,
    this.shareToken,
    this.budgetPlan = const {},
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String title;
  final String destination;

  /// ISO 3166-1 alpha-2
  final String country;
  final DateTime startDate;
  final DateTime endDate;
  final double budget;
  final String baseCurrency;
  final String? coverUrl;
  final String owner;
  final List<TripMember> members;
  final TripPreferences preferences;
  final String? shareToken;

  /// Planned spending per expense category (from the AI plan); empty when there is none.
  final Map<String, double> budgetPlan;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  int get days => tripDays(startDate, endDate);
  bool isOwner(String? userId) => userId != null && owner == userId;
  bool isMember(String? userId) => userId != null && members.any((m) => m.user.id == userId);

  /// Past / Ongoing / Upcoming, by calendar day.
  String get phase {
    final now = DateTime.now().toUtc();
    final today = DateTime.utc(now.year, now.month, now.day);
    final end = DateTime.utc(endDate.year, endDate.month, endDate.day);
    final start = DateTime.utc(startDate.year, startDate.month, startDate.day);
    if (end.isBefore(today)) return 'Past';
    if (!start.isAfter(today)) return 'Ongoing';
    return 'Upcoming';
  }

  factory Trip.fromJson(Map<String, dynamic> j) => Trip(
        id: str(j['_id']),
        title: str(j['title']),
        destination: str(j['destination']),
        country: str(j['country']),
        startDate: utcDate(j['startDate']),
        endDate: utcDate(j['endDate']),
        budget: dbl(j['budget']),
        baseCurrency: str(j['baseCurrency'], 'EUR'),
        coverUrl: strOrNull(j['coverUrl']),
        owner: str(j['owner']),
        members: asMapList(j['members']).map(TripMember.fromJson).toList(),
        preferences: TripPreferences.fromJson(asMap(j['preferences'])),
        shareToken: strOrNull(j['shareToken']),
        budgetPlan: {for (final e in asMap(j['budgetPlan']).entries) e.key: dbl(e.value)},
        createdAt: dateOrNull(j['createdAt']),
        updatedAt: dateOrNull(j['updatedAt']),
      );
}
