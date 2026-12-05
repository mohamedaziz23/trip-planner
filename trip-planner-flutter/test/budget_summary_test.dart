import 'package:flutter_test/flutter_test.dart';
import 'package:trip_planner/core/models/trip.dart';
import 'package:trip_planner/core/models/trip_docs.dart';
import 'package:trip_planner/core/models/user.dart';
import 'package:trip_planner/features/budget/expense_summary.dart';

Trip trip({double budget = 1000, List<String> members = const ['a', 'b', 'c']}) => Trip(
      id: 't1',
      title: 'Trip',
      destination: 'Rome',
      country: 'IT',
      startDate: DateTime.utc(2027, 7, 1),
      endDate: DateTime.utc(2027, 7, 5),
      budget: budget,
      baseCurrency: 'EUR',
      owner: members.first,
      members: [for (final m in members) TripMember(user: UserRef(id: m, name: m.toUpperCase()), role: 'editor')],
      preferences: const TripPreferences(),
    );

Expense expense(String id, double amount, String paidBy, {List<String> split = const [], String category = 'food', String date = '2027-07-01'}) => Expense(
      id: id,
      trip: 't1',
      label: id,
      amount: amount,
      currency: 'EUR',
      amountInBase: amount,
      rateUsed: 1,
      category: category,
      date: DateTime.parse('${date}T00:00:00.000Z'),
      paidBy: UserRef(id: paidBy, name: paidBy.toUpperCase()),
      splitBetween: split,
    );

double sumBalances(ExpenseSummary s) => s.balances.fold(0.0, (a, b) => a + b.balance);

void main() {
  test('empty list: nothing spent, no alert, everybody at 0', () {
    final s = summarize(trip(), const []);
    expect(s.spent, 0);
    expect(s.percent, 0);
    expect(s.alert, isFalse);
    expect(s.remaining, 1000);
    expect(s.byCategory, isEmpty);
    expect(s.byDay, isEmpty);
    expect(s.settlements, isEmpty);
    expect(s.balances.map((b) => b.balance), everyElement(0));
    expect(s.balances.map((b) => b.name), ['A', 'B', 'C']);
  });

  test('empty split means everybody shares the cost', () {
    final s = summarize(trip(), [expense('e1', 90, 'a')]);
    expect(s.balances.firstWhere((b) => b.id == 'a').balance, 60);
    expect(s.balances.firstWhere((b) => b.id == 'b').balance, -30);
    expect(s.balances.firstWhere((b) => b.id == 'c').balance, -30);
    expect(s.settlements.length, 2);
    expect(s.settlements.every((x) => x.to == 'A' && x.amount == 30), isTrue);
  });

  test('split subset only charges the participants', () {
    final s = summarize(trip(), [expense('e1', 50, 'a', split: ['a', 'b'])]);
    expect(s.balances.firstWhere((b) => b.id == 'a').balance, 25);
    expect(s.balances.firstWhere((b) => b.id == 'b').balance, -25);
    expect(s.balances.firstWhere((b) => b.id == 'c').balance, 0);
    expect(s.settlements.single.from, 'B');
    expect(s.settlements.single.to, 'A');
    expect(s.settlements.single.amount, 25);
  });

  test('balances sum to ~0 and settlements settle every balance', () {
    final expenses = [
      expense('e1', 100.10, 'a'),
      expense('e2', 33.33, 'b', split: ['a', 'c']),
      expense('e3', 71.07, 'c', split: ['b']),
      expense('e4', 12.5, 'a', split: ['a']),
      expense('e5', 250, 'b'),
    ];
    final s = summarize(trip(), expenses);
    expect(sumBalances(s).abs(), lessThan(0.05));

    final net = {for (final b in s.balances) b.id: b.balance};
    for (final x in s.settlements) {
      net[x.fromId] = net[x.fromId]! + x.amount;
      net[x.toId] = net[x.toId]! - x.amount;
    }
    for (final v in net.values) {
      expect(v.abs(), lessThan(0.05));
    }
  });

  test('greedy: the biggest debtor pays the biggest creditor first', () {
    // a paid 120, b paid 30, all share 150/3 = 50 each -> a +70, b -20, c -50
    final s = summarize(trip(), [expense('e1', 120, 'a', split: ['a', 'b', 'c']), expense('e2', 30, 'b', split: ['a', 'b', 'c'])]);
    expect(s.settlements.length, 2);
    expect(s.settlements[0].from, 'C');
    expect(s.settlements[0].to, 'A');
    expect(s.settlements[0].amount, 50);
    expect(s.settlements[1].from, 'B');
    expect(s.settlements[1].amount, 20);
  });

  test('alert threshold is 80 % of the budget, only when a budget is set', () {
    expect(summarize(trip(), [expense('e', 799, 'a')]).alert, isFalse);
    final at = summarize(trip(), [expense('e', 800, 'a')]);
    expect(at.alert, isTrue);
    expect(at.exceeded, isFalse);
    expect(at.percent, closeTo(80, 0.0001));
    final over = summarize(trip(), [expense('e', 1200, 'a')]);
    expect(over.exceeded, isTrue);
    expect(over.remaining, -200);
    final noBudget = summarize(trip(budget: 0), [expense('e', 5000, 'a')]);
    expect(noBudget.alert, isFalse);
    expect(noBudget.percent, 0);
  });

  test('byCategory is sorted by total desc, byDay by date asc', () {
    final s = summarize(trip(), [
      expense('e1', 10, 'a', category: 'food', date: '2027-07-03'),
      expense('e2', 80, 'a', category: 'transport', date: '2027-07-01'),
      expense('e3', 25, 'a', category: 'food', date: '2027-07-03'),
      expense('e4', 5, 'a', category: 'health', date: '2027-07-02'),
    ]);
    expect(s.byCategory.map((c) => c.category), ['transport', 'food', 'health']);
    expect(s.byCategory[1].total, 35);
    expect(s.byDay.map((d) => d.date), ['2027-07-01', '2027-07-02', '2027-07-03']);
    expect(s.byDay.last.total, 35);
    expect(s.spent, 120);
  });

  test('payers and participants who left the trip show as "Former participant"', () {
    final s = summarize(trip(members: ['a', 'b']), [expense('e1', 60, 'ghost', split: ['ghost', 'a', 'b'])]);
    expect(s.balances.length, 3);
    expect(s.balances.firstWhere((b) => b.id == 'ghost').name, formerParticipant);
    expect(s.balances.firstWhere((b) => b.id == 'ghost').balance, 40);
    expect(s.settlements.every((x) => x.to == formerParticipant), isTrue);
    expect(sumBalances(s).abs(), lessThan(0.05));
  });

  test('tiny balances (< 0.01) produce no settlement', () {
    final s = summarize(trip(), [expense('e1', 0.02, 'a', split: ['a', 'b'])]);
    expect(s.settlements, isEmpty);
  });
}
