import 'package:flutter_test/flutter_test.dart';
import 'package:trip_planner/core/models/trip_docs.dart';
import 'package:trip_planner/features/checklist/checklist_logic.dart';

ChecklistItem item(String id, String label, {String category = 'other', bool packed = false}) =>
    ChecklistItem(id: id, trip: 't', label: label, category: category, isPacked: packed);

void main() {
  final items = [
    item('1', 'Passport', category: 'documents', packed: true),
    item('2', 'Visa', category: 'documents'),
    item('3', 'adapter', category: 'electronics'),
    item('4', 'T-shirts', category: 'clothing', packed: true),
    item('5', 'Mystery', category: 'unknown-category'),
    item('6', 'Charger', category: 'electronics', packed: true),
  ];

  test('progress counts packed items and rounds the percentage', () {
    final p = checklistProgress(items);
    expect(p.packed, 3);
    expect(p.total, 6);
    expect(p.percent, 50);
    expect(checklistProgress(const []).percent, 0);
    expect(checklistProgress([item('a', 'x'), item('b', 'y'), item('c', 'z', packed: true)]).percent, 33);
  });

  test('groups follow the category order and drop empty groups', () {
    final groups = groupChecklist(items, ChecklistFilter.all);
    expect(groups.map((g) => g.category), ['documents', 'clothing', 'electronics', 'other']);
  });

  test('unpacked items come first, then alphabetical (case-insensitive)', () {
    final groups = groupChecklist(items, ChecklistFilter.all);
    expect(groups.first.items.map((i) => i.label), ['Visa', 'Passport']);
    final electronics = groups.firstWhere((g) => g.category == 'electronics');
    expect(electronics.items.map((i) => i.label), ['adapter', 'Charger']);
  });

  test('filters keep only to-pack / packed items', () {
    final todo = groupChecklist(items, ChecklistFilter.todo);
    expect(todo.expand((g) => g.items).map((i) => i.id).toSet(), {'2', '3', '5'});
    final packed = groupChecklist(items, ChecklistFilter.packed);
    expect(packed.expand((g) => g.items).every((i) => i.isPacked), isTrue);
    expect(packed.map((g) => g.category), ['documents', 'clothing', 'electronics']);
  });

  test('unknown categories fall back to "other" instead of disappearing', () {
    final other = groupChecklist(items, ChecklistFilter.all).last;
    expect(other.category, 'other');
    expect(other.items.single.label, 'Mystery');
  });

  test('empty list gives no groups', () {
    expect(groupChecklist(const [], ChecklistFilter.all), isEmpty);
  });
}
