import '../../core/models/trip_docs.dart';
import '../../core/util/format.dart';

/// Maximum number of photos per journal entry (the API accepts 12, the PWA UI 6).
const maxJournalPhotos = 6;

/// The body is the only required field of an entry.
String? validateJournalBody(String value) => value.trim().isEmpty ? 'Write something about your day' : null;

/// GPS coordinates are stored with 6 decimals (about 10 cm).
double roundCoord(double v) => (v * 1000000).round() / 1000000;

/// Only the author of an entry can edit or delete it.
bool canEditEntry(JournalEntry entry, String? userId) => userId != null && entry.author.id == userId;

/// Local calendar day -> the UTC midnight ISO string the API stores.
String journalDateIso(DateTime localDay) => DateTime.utc(localDay.year, localDay.month, localDay.day).toIso8601String();

/// Payload of POST/PATCH `/trips/:id/journal` (also the editable part of the local document).
Map<String, dynamic> journalPayload({
  required String title,
  required String body,
  required DateTime date,
  required String mood,
  String? placeId,
  double? lat,
  double? lng,
  List<String> photos = const [],
}) =>
    {
      'title': title.trim(),
      'body': body.trim(),
      'date': journalDateIso(date),
      'mood': mood,
      'place': (placeId == null || placeId.isEmpty) ? null : placeId,
      'lat': lat == null ? null : roundCoord(lat),
      'lng': lng == null ? null : roundCoord(lng),
      'photos': List<String>.of(photos),
    };

/// Newest day first; entries of the same day keep their relative order.
List<JournalEntry> sortJournal(Iterable<JournalEntry> entries) {
  final list = entries.toList();
  final indexed = {for (var i = 0; i < list.length; i++) list[i].id: i};
  list.sort((a, b) {
    final byDate = b.date.compareTo(a.date);
    return byDate != 0 ? byDate : (indexed[a.id] ?? 0).compareTo(indexed[b.id] ?? 0);
  });
  return list;
}

/// Title of an entry card: its title, or the long date when it has none.
String entryHeading(JournalEntry entry) => entry.title.trim().isNotEmpty ? entry.title.trim() : formatDate(entry.date, pattern: 'EEEE d MMMM');

/// "48.85840, 2.29450"
String coordsLabel(double lat, double lng) => '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
