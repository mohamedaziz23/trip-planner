import 'package:intl/intl.dart';

/// "1 Jul 2027". Dates are UTC calendar days (a trip day has no time zone).
String formatDate(DateTime? d, {String pattern = 'd MMM y'}) => d == null ? '' : DateFormat(pattern).format(d.toUtc());

String formatDateTime(DateTime d) => DateFormat('d MMM, HH:mm').format(d.toLocal());

/// yyyy-MM-dd, the value sent to / read from date pickers.
String toDateInput(DateTime? d) => d == null ? '' : DateFormat('yyyy-MM-dd').format(d.toUtc());

DateTime parseDateInput(String yyyyMmDd) => DateTime.parse('${yyyyMmDd}T00:00:00.000Z');

String formatMoney(num amount, String currency) {
  try {
    final f = NumberFormat.simpleCurrency(name: currency);
    // currencies whose symbol is a word ("din" for TND) read badly glued to the number: use "0.000 TND"
    if (RegExp(r'^[A-Za-z]{2,}$').hasMatch(f.currencySymbol)) {
      return '${NumberFormat.currency(name: currency, symbol: '').format(amount).trim()} $currency';
    }
    return f.format(amount);
  } catch (_) {
    return '${amount.toStringAsFixed(2)} $currency';
  }
}

String formatMinutes(num min) {
  if (min <= 0) return '0 min';
  final h = min ~/ 60;
  final m = (min % 60).round();
  if (h == 0) return '$m min';
  return m > 0 ? '$h h $m min' : '$h h';
}

/// Number of calendar days of a trip, inclusive (same rule as the API).
int tripDays(DateTime start, DateTime end) {
  final a = DateTime.utc(start.toUtc().year, start.toUtc().month, start.toUtc().day);
  final b = DateTime.utc(end.toUtc().year, end.toUtc().month, end.toUtc().day);
  final n = b.difference(a).inDays + 1;
  return n < 1 ? 1 : n;
}

/// Calendar date of day `day` (1-based) of a trip starting on `start`.
DateTime dayDate(DateTime start, int day) => start.toUtc().add(Duration(days: day - 1));

String capitalize(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String relativeTime(DateTime when) {
  final diff = DateTime.now().difference(when);
  if (diff.inSeconds < 45) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  if (diff.inDays < 7) return '${diff.inDays} d ago';
  return formatDate(when);
}

String initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
}
