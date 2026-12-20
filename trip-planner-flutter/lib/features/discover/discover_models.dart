import '../../core/util/json.dart';

/// The API sends the date of a day as `YYYY-MM-DD`, with no timezone. `DateTime.parse` would read
/// that as LOCAL midnight and `toUtc()` would then move it to the day before east of UTC, so the
/// day stamp is pinned to UTC here. Full timestamps (which carry their own `Z`) are left alone.
DateTime? _utcDay(dynamic v) => dateOrNull(v is String && v.length == 10 ? '${v}T00:00:00Z' : v);

// What the API answers under /trips/:id/discover/* (trip-planner-api/src/modules/trips/discover.service.ts).
// Nothing here is stored: these are suggestions, read online and shown as they arrive.

// ----------------------------------------------------------------- flights
class Airport {
  const Airport({required this.iata, required this.name, required this.city});

  final String iata;
  final String name;
  final String city;

  /// "CDG - Paris Charles de Gaulle", or just the code when the name is missing.
  String get label => name.isEmpty ? iata : '$iata · $name';

  factory Airport.fromJson(Map<String, dynamic> j) => Airport(iata: str(j['iata']), name: str(j['name']), city: str(j['city']));
}

class FlightOption {
  const FlightOption({
    required this.airline,
    required this.stops,
    required this.durationMin,
    required this.departTime,
    required this.arriveTime,
    required this.priceMin,
    required this.priceMax,
    required this.note,
  });

  final String airline;

  /// 0 = direct.
  final int stops;
  final int durationMin;

  /// Local times as "HH:MM"; empty when the estimate did not give one.
  final String departTime;
  final String arriveTime;

  /// Estimated return fare for one adult, in the trip currency.
  final double priceMin;
  final double priceMax;
  final String note;

  bool get isDirect => stops == 0;

  factory FlightOption.fromJson(Map<String, dynamic> j) => FlightOption(
        airline: str(j['airline']),
        stops: integer(j['stops']),
        durationMin: integer(j['durationMin']),
        departTime: str(j['departTime']),
        arriveTime: str(j['arriveTime']),
        priceMin: dbl(j['priceMin']),
        priceMax: dbl(j['priceMax']),
        note: str(j['note']),
      );
}

class BookingLink {
  const BookingLink({required this.label, required this.url});

  final String label;
  final String url;

  factory BookingLink.fromJson(Map<String, dynamic> j) => BookingLink(label: str(j['label']), url: str(j['url']));
}

class FlightSuggestions {
  const FlightSuggestions({
    required this.origin,
    required this.destination,
    required this.departDate,
    required this.returnDate,
    required this.currency,
    required this.adults,
    required this.options,
    required this.links,
  });

  final Airport origin;
  final Airport destination;
  final String departDate;
  final String returnDate;
  final String currency;
  final int adults;
  final List<FlightOption> options;

  /// Searches pre-filled with the route and the dates, on the real booking sites.
  final List<BookingLink> links;

  factory FlightSuggestions.fromJson(Map<String, dynamic> j) => FlightSuggestions(
        origin: Airport.fromJson(asMap(j['origin'])),
        destination: Airport.fromJson(asMap(j['destination'])),
        departDate: str(j['departDate']),
        returnDate: str(j['returnDate']),
        currency: str(j['currency'], 'EUR'),
        adults: integer(asMap(j['travellers'])['adults'], 1),
        options: asMapList(j['options']).map(FlightOption.fromJson).toList(),
        links: asMapList(j['links']).map(BookingLink.fromJson).toList(),
      );
}

// ----------------------------------------------------------------- places to stay
/// The three price levels a traveller can ask for, judged against the local market.
const priceBands = ['budget', 'mid', 'comfort'];

const priceBandLabels = {'budget': 'Budget', 'mid': 'Mid-range', 'comfort': 'Comfort'};

class HotelSuggestion {
  const HotelSuggestion({
    required this.id,
    required this.name,
    required this.kind,
    required this.address,
    required this.stars,
    required this.website,
    required this.phone,
    required this.lat,
    required this.lng,
    required this.distanceKm,
    this.pricePerNight,
    this.band,
  });

  final String id;
  final String name;

  /// hotel, hostel, guest_house, apartment or motel, as OpenStreetMap tags it.
  final String kind;
  final String address;
  final int? stars;
  final String website;
  final String phone;
  final double lat;
  final double lng;

  /// Distance from the centre of the destination.
  final double distanceKm;

  /// Estimated cost of one night for the whole party, in the trip currency. Null when the stay was
  /// not priced: OpenStreetMap has no prices, so this is an AI estimate shown as such.
  final double? pricePerNight;

  /// budget, mid or comfort; null when the stay was not priced.
  final String? band;

  String get kindLabel => kind.replaceAll('_', ' ');

  factory HotelSuggestion.fromJson(Map<String, dynamic> j) => HotelSuggestion(
        id: str(j['id']),
        name: str(j['name']),
        kind: str(j['kind'], 'hotel'),
        address: str(j['address']),
        stars: integerOrNull(j['stars']),
        website: str(j['website']),
        phone: str(j['phone']),
        lat: dbl(j['lat']),
        lng: dbl(j['lng']),
        distanceKm: dbl(j['distanceKm']),
        pricePerNight: dblOrNull(j['pricePerNight']),
        band: strOrNull(j['band']),
      );
}

class HotelSuggestions {
  const HotelSuggestions({
    required this.items,
    required this.radiusKm,
    required this.preferred,
    required this.lat,
    required this.lng,
    this.band,
    this.pricesEstimated = false,
  });

  final List<HotelSuggestion> items;
  final double radiusKm;

  /// The trip's accommodation preference when it narrowed the search, null when everything was listed.
  final String? preferred;
  final double lat;
  final double lng;

  /// The price level that was asked for, null when everything was listed.
  final String? band;

  /// True when the prices below really came back. A band can be asked for and the pricing still
  /// fail, and then the list must not pretend it was matched to that level.
  final bool pricesEstimated;

  factory HotelSuggestions.fromJson(Map<String, dynamic> j) {
    final dest = asMap(j['destination']);
    return HotelSuggestions(
      items: asMapList(j['items']).map(HotelSuggestion.fromJson).toList(),
      radiusKm: dbl(j['radiusKm'], 5),
      preferred: strOrNull(j['preferred']),
      lat: dbl(dest['lat']),
      lng: dbl(dest['lng']),
      band: strOrNull(j['band']),
      pricesEstimated: boolean(j['pricesEstimated']),
    );
  }
}

// ----------------------------------------------------------------- what to do, day by day
class DayIdea {
  const DayIdea({
    required this.name,
    required this.category,
    required this.address,
    required this.lat,
    required this.lng,
    required this.durationMin,
    required this.estimatedCost,
    required this.bestTime,
    required this.notes,
  });

  final String name;
  final String category;
  final String address;
  final double lat;
  final double lng;
  final int durationMin;
  final double estimatedCost;

  /// morning, afternoon or evening.
  final String bestTime;
  final String notes;

  factory DayIdea.fromJson(Map<String, dynamic> j) => DayIdea(
        name: str(j['name']),
        category: str(j['category'], 'sight'),
        address: str(j['address']),
        lat: dbl(j['lat']),
        lng: dbl(j['lng']),
        durationMin: integer(j['durationMin'], 90),
        estimatedCost: dbl(j['estimatedCost']),
        bestTime: str(j['bestTime'], 'morning'),
        notes: str(j['notes']),
      );
}

class DayIdeas {
  const DayIdeas({required this.day, required this.date, required this.theme, required this.items});

  final int day;
  final DateTime? date;

  /// One line on the shape of the day ("Old town and the waterfront").
  final String theme;
  final List<DayIdea> items;

  factory DayIdeas.fromJson(Map<String, dynamic> j) => DayIdeas(
        day: integer(j['day'], 1),
        date: _utcDay(j['date']),
        theme: str(j['theme']),
        items: asMapList(j['items']).map(DayIdea.fromJson).toList(),
      );
}

class DayIdeasResult {
  const DayIdeasResult({required this.days, required this.currency});

  final List<DayIdeas> days;
  final String currency;

  factory DayIdeasResult.fromJson(Map<String, dynamic> j) => DayIdeasResult(
        days: asMapList(j['days']).map(DayIdeas.fromJson).toList(),
        currency: str(j['currency'], 'EUR'),
      );
}

// ----------------------------------------------------------------- a place to stay for each day
class DayStay {
  const DayStay({required this.day, required this.date, required this.area, required this.fromItinerary, required this.stay, required this.reason});

  final int day;
  final DateTime? date;

  /// What that day is built around, taken from the places already planned.
  final String area;

  /// False when nothing was planned that day and the destination centre was used instead.
  final bool fromItinerary;
  final HotelSuggestion? stay;

  /// One line on why this stay for this day.
  final String reason;

  factory DayStay.fromJson(Map<String, dynamic> j) => DayStay(
        day: integer(j['day'], 1),
        date: _utcDay(j['date']),
        area: str(j['area']),
        fromItinerary: boolean(j['fromItinerary']),
        stay: j['stay'] == null ? null : HotelSuggestion.fromJson(asMap(j['stay'])),
        reason: str(j['reason']),
      );
}

class DayStaysResult {
  const DayStaysResult({required this.days, required this.band, required this.currency, required this.nights});

  final List<DayStay> days;
  final String band;
  final String currency;
  final int nights;

  factory DayStaysResult.fromJson(Map<String, dynamic> j) => DayStaysResult(
        days: asMapList(j['days']).map(DayStay.fromJson).toList(),
        band: str(j['band'], 'mid'),
        currency: str(j['currency'], 'EUR'),
        nights: integer(j['nights'], 1),
      );
}
