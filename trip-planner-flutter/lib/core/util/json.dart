// Tolerant readers for the JSON returned by the API (and stored locally).

String str(dynamic v, [String fallback = '']) => v is String ? v : (v == null ? fallback : v.toString());

String? strOrNull(dynamic v) => v is String && v.isNotEmpty ? v : null;

double dbl(dynamic v, [double fallback = 0]) => v is num ? v.toDouble() : (v is String ? (double.tryParse(v) ?? fallback) : fallback);

double? dblOrNull(dynamic v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

int integer(dynamic v, [int fallback = 0]) => v is num ? v.toInt() : (v is String ? (int.tryParse(v) ?? fallback) : fallback);

int? integerOrNull(dynamic v) => v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);

bool boolean(dynamic v, [bool fallback = false]) => v is bool ? v : fallback;

/// ISO string -> UTC DateTime (dates are displayed in UTC, like the web app).
DateTime utcDate(dynamic v) {
  if (v is String) return DateTime.tryParse(v)?.toUtc() ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
  return DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
}

DateTime? dateOrNull(dynamic v) => v is String ? DateTime.tryParse(v)?.toUtc() : null;

List<String> strList(dynamic v) => v is List ? v.map((e) => str(e)).toList() : <String>[];

/// Casts any decoded JSON map (including Map of dynamic keys) to a string-keyed map, deeply.
Map<String, dynamic> asMap(dynamic v) {
  if (v is! Map) return <String, dynamic>{};
  return v.map((key, value) => MapEntry(key.toString(), _deep(value)));
}

dynamic _deep(dynamic v) {
  if (v is Map) return asMap(v);
  if (v is List) return v.map(_deep).toList();
  return v;
}

List<Map<String, dynamic>> asMapList(dynamic v) => v is List ? v.map(asMap).toList() : <Map<String, dynamic>>[];
