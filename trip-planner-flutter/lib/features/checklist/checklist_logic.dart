import '../../core/models/trip_docs.dart';
import '../../core/util/constants.dart';

enum ChecklistFilter { all, todo, packed }

/// The non-empty items of one category, unpacked first then by label.
class ChecklistGroup {
  const ChecklistGroup(this.category, this.items);
  final String category;
  final List<ChecklistItem> items;
}

class ChecklistProgress {
  const ChecklistProgress(this.packed, this.total);
  final int packed;
  final int total;

  /// 0-100, rounded.
  int get percent => total == 0 ? 0 : (packed / total * 100).round();
}

ChecklistProgress checklistProgress(List<ChecklistItem> items) => ChecklistProgress(items.where((i) => i.isPacked).length, items.length);

bool _matches(ChecklistItem i, ChecklistFilter f) => switch (f) {
      ChecklistFilter.all => true,
      ChecklistFilter.todo => !i.isPacked,
      ChecklistFilter.packed => i.isPacked,
    };

/// Filters the items and groups them by [checklistCategories] (that order, empty groups dropped).
/// Items with an unknown category end up in "other" instead of disappearing.
List<ChecklistGroup> groupChecklist(List<ChecklistItem> items, ChecklistFilter filter) {
  final groups = <String, List<ChecklistItem>>{for (final c in checklistCategories) c: []};
  for (final i in items) {
    if (!_matches(i, filter)) continue;
    (groups[i.category] ?? groups['other']!).add(i);
  }
  for (final list in groups.values) {
    list.sort((a, b) {
      if (a.isPacked != b.isPacked) return a.isPacked ? 1 : -1;
      return a.label.toLowerCase().compareTo(b.label.toLowerCase());
    });
  }
  return [
    for (final e in groups.entries)
      if (e.value.isNotEmpty) ChecklistGroup(e.key, e.value),
  ];
}
