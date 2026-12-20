import 'package:flutter_test/flutter_test.dart';
import 'package:trip_planner/features/discover/discover_models.dart';

// Reading the answers of /trips/:id/discover/*. The API validates and trims everything, but the
// client must survive a field that is missing, null or of the wrong type, like every other model here.

void main() {
  group('flights', () {
    final json = {
      'origin': {'iata': 'CDG', 'name': 'Paris Charles de Gaulle', 'city': 'Paris'},
      'destination': {'iata': 'FCO', 'name': 'Rome Fiumicino', 'city': 'Rome'},
      'departDate': '2027-07-01',
      'returnDate': '2027-07-05',
      'travellers': {'adults': 2, 'children': 1, 'infants': 0},
      'currency': 'EUR',
      'options': [
        {'airline': 'Air France', 'stops': 0, 'durationMin': 135, 'departTime': '08:15', 'arriveTime': '10:30', 'priceMin': 120, 'priceMax': 180, 'note': 'Cabin bag only'},
        {'airline': 'Lufthansa', 'stops': 1, 'durationMin': 280, 'priceMin': 95.5, 'priceMax': 140},
      ],
      'links': [
        {'label': 'Google Flights', 'url': 'https://www.google.com/travel/flights?q=x'},
      ],
      'estimated': true,
    };

    test('reads the route, the travellers and every option', () {
      final r = FlightSuggestions.fromJson(json);
      expect(r.origin.iata, 'CDG');
      expect(r.destination.city, 'Rome');
      expect(r.adults, 2);
      expect(r.currency, 'EUR');
      expect(r.options.length, 2);
      expect(r.links.single.label, 'Google Flights');
    });

    test('a direct flight is direct; missing times stay empty', () {
      final r = FlightSuggestions.fromJson(json);
      expect(r.options.first.isDirect, isTrue);
      expect(r.options.first.departTime, '08:15');
      expect(r.options[1].isDirect, isFalse);
      expect(r.options[1].departTime, '');
      expect(r.options[1].priceMin, 95.5);
    });

    test('an airport without a name falls back to its code', () {
      final a = Airport.fromJson({'iata': 'TUN', 'name': '', 'city': 'Tunis'});
      expect(a.label, 'TUN');
      expect(Airport.fromJson({'iata': 'TUN', 'name': 'Tunis Carthage'}).label, 'TUN · Tunis Carthage');
    });

    test('an empty answer gives no option and no link', () {
      final r = FlightSuggestions.fromJson(const {});
      expect(r.options, isEmpty);
      expect(r.links, isEmpty);
      expect(r.adults, 1);
      expect(r.currency, 'EUR');
    });
  });

  group('places to stay', () {
    test('reads what OpenStreetMap gave and keeps the rest empty', () {
      final r = HotelSuggestions.fromJson({
        'destination': {'name': 'Rome', 'lat': 41.9, 'lng': 12.5},
        'radiusKm': 5,
        'preferred': 'hotel',
        'items': [
          {'id': 'node/1', 'name': 'Hotel Centro', 'kind': 'hotel', 'address': 'Via Roma 1', 'stars': 4, 'website': 'https://x.test', 'phone': '', 'lat': 41.9, 'lng': 12.5, 'distanceKm': 0.4},
          {'id': 'way/2', 'name': 'Ostello Giallo', 'kind': 'guest_house', 'lat': 41.8, 'lng': 12.4, 'distanceKm': 2.1},
        ],
      });
      expect(r.preferred, 'hotel');
      expect(r.radiusKm, 5);
      expect(r.items.first.stars, 4);
      expect(r.items[1].stars, isNull, reason: 'OSM often has no star rating');
      expect(r.items[1].address, '');
      expect(r.items[1].kindLabel, 'guest house', reason: 'OSM tags use underscores, people do not');
    });

    test('no preference and no result is a valid answer', () {
      final r = HotelSuggestions.fromJson(const {'items': []});
      expect(r.preferred, isNull);
      expect(r.items, isEmpty);
    });
  });

  group('day ideas', () {
    test('reads the days, their theme and their items', () {
      final r = DayIdeasResult.fromJson({
        'currency': 'TND',
        'days': [
          {
            'day': 1,
            'date': '2027-07-01',
            'theme': 'The medina',
            'items': [
              {'name': 'Zitouna Mosque', 'category': 'sight', 'lat': 36.797, 'lng': 10.171, 'durationMin': 60, 'estimatedCost': 0, 'bestTime': 'morning', 'notes': 'Cover your shoulders'},
            ],
          },
        ],
      });
      expect(r.currency, 'TND');
      expect(r.days.single.day, 1);
      expect(r.days.single.date, DateTime.utc(2027, 7, 1));
      expect(r.days.single.theme, 'The medina');
      final idea = r.days.single.items.single;
      expect(idea.name, 'Zitouna Mosque');
      expect(idea.estimatedCost, 0);
      expect(idea.bestTime, 'morning');
    });

    test('a half-filled idea keeps safe defaults', () {
      final idea = DayIdea.fromJson(const {'name': 'Somewhere', 'lat': 1, 'lng': 2});
      expect(idea.category, 'sight');
      expect(idea.durationMin, 90);
      expect(idea.bestTime, 'morning');
      expect(idea.notes, '');
    });
  });
}
