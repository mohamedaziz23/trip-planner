// Validation rules of the forum: same limits and messages as the API
// (trip-planner-api/src/modules/forum/forum.routes.ts).

const forumTitleMin = 10;
const forumTitleMax = 120;
const forumBodyMin = 20;
const forumBodyMax = 5000;
const forumMaxTags = 5;
const forumTagMax = 60;
const forumReasonMin = 3;
const forumReasonMax = 500;

/// Same as `uniqTags` of the API: trim, lowercase, drop empty ones, remove duplicates, keep [limit].
List<String> normaliseTags(Iterable<String> tags, {int limit = forumMaxTags}) {
  final seen = <String>{};
  for (final raw in tags) {
    final t = raw.trim().toLowerCase();
    if (t.isNotEmpty) seen.add(t);
  }
  return seen.take(limit).toList();
}

/// "Lisbon, Portugal" -> ['lisbon', 'portugal'] (text typed or pasted in the tag input).
List<String> splitTagInput(String input) => input.split(',').map((t) => t.trim().toLowerCase()).where((t) => t.isNotEmpty).toList();

String? validateTitle(String value) {
  final n = value.trim().length;
  return n < forumTitleMin || n > forumTitleMax ? 'Title must be 10 to 120 characters' : null;
}

String? validateBody(String value) {
  final n = value.trim().length;
  return n < forumBodyMin || n > forumBodyMax ? 'Body must be 20 to 5000 characters' : null;
}

String? validateTags(List<String> tags) {
  if (tags.isEmpty) return 'Add at least one destination tag';
  if (tags.length > forumMaxTags) return 'Five destinations at most';
  if (tags.any((t) => t.length > forumTagMax)) return 'A destination must be 60 characters or fewer';
  return null;
}

String? validateReason(String value) {
  final n = value.trim().length;
  return n < forumReasonMin || n > forumReasonMax ? 'Reason must be 3 to 500 characters' : null;
}

/// Reply (max 5000) or comment (max 500).
String? validateReplyBody(String value, {required int max}) {
  final n = value.trim().length;
  if (n == 0) return 'Write something first';
  if (n > max) return 'Max $max characters';
  return null;
}
