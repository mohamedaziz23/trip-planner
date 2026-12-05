import '../../core/models/trip.dart';
import '../../core/models/trip_docs.dart';
import '../../core/util/format.dart';

/// Total spent in one category (in the trip's base currency).
class CategoryTotal {
  const CategoryTotal(this.category, this.total);
  final String category;
  final double total;
}

/// Total spent on one calendar day; [date] is `yyyy-MM-dd` (UTC).
class DayTotal {
  const DayTotal(this.date, this.total);
  final String date;
  final double total;
}

/// Net position of one person: positive = is owed money, negative = owes money.
class MemberBalance {
  const MemberBalance(this.id, this.name, this.balance);
  final String id;
  final String name;
  final double balance;
}

/// `from` pays `to` [amount] (in the trip's base currency).
class Settlement {
  const Settlement({required this.fromId, required this.from, required this.toId, required this.to, required this.amount});
  final String fromId;
  final String from;
  final String toId;
  final String to;
  final double amount;
}

class ExpenseSummary {
  const ExpenseSummary({
    required this.spent,
    required this.percent,
    required this.alert,
    required this.remaining,
    required this.byCategory,
    required this.byDay,
    required this.balances,
    required this.settlements,
  });

  final double spent;

  /// Share of the budget used (0 when the trip has no budget).
  final double percent;

  /// true when a budget is set and at least 80 % of it is used.
  final bool alert;
  final double remaining;
  final List<CategoryTotal> byCategory;
  final List<DayTotal> byDay;
  final List<MemberBalance> balances;
  final List<Settlement> settlements;

  bool get exceeded => percent >= 100;
}

const formerParticipant = 'Former participant';

double _round(double n) => (n * 100).round() / 100;

class _Due {
  _Due(this.id, this.amount);
  final String id;
  double amount;
}

/// Same computation as the API's `GET /trips/:id/expenses/summary` and the PWA's `summarize`,
/// done locally so it works offline.
ExpenseSummary summarize(Trip trip, List<Expense> expenses) {
  var spent = 0.0;
  final byCategory = <String, double>{};
  final byDay = <String, double>{};
  final balances = <String, double>{for (final m in trip.members) m.user.id: 0};

  for (final e in expenses) {
    spent += e.amountInBase;
    byCategory[e.category] = (byCategory[e.category] ?? 0) + e.amountInBase;
    final day = toDateInput(e.date);
    byDay[day] = (byDay[day] ?? 0) + e.amountInBase;
    final split = e.splitBetween.isNotEmpty ? e.splitBetween : balances.keys.toList();
    balances[e.paidBy.id] = (balances[e.paidBy.id] ?? 0) + e.amountInBase;
    if (split.isEmpty) continue;
    final share = e.amountInBase / split.length;
    for (final id in split) {
      balances[id] = (balances[id] ?? 0) - share;
    }
  }

  final names = <String, String>{for (final m in trip.members) m.user.id: m.user.name};
  String nameOf(String id) => names[id] ?? formerParticipant;

  // Greedy settlement: the biggest debtor pays the biggest creditor.
  final debtors = <_Due>[
    for (final entry in balances.entries)
      if (entry.value < -0.01) _Due(entry.key, -entry.value),
  ]..sort((a, b) => b.amount.compareTo(a.amount));
  final creditors = <_Due>[
    for (final entry in balances.entries)
      if (entry.value > 0.01) _Due(entry.key, entry.value),
  ]..sort((a, b) => b.amount.compareTo(a.amount));

  final settlements = <Settlement>[];
  var i = 0;
  var j = 0;
  while (i < debtors.length && j < creditors.length) {
    final pay = debtors[i].amount < creditors[j].amount ? debtors[i].amount : creditors[j].amount;
    settlements.add(Settlement(
      fromId: debtors[i].id,
      from: nameOf(debtors[i].id),
      toId: creditors[j].id,
      to: nameOf(creditors[j].id),
      amount: _round(pay),
    ));
    debtors[i].amount -= pay;
    creditors[j].amount -= pay;
    if (debtors[i].amount < 0.01) i++;
    if (creditors[j].amount < 0.01) j++;
  }

  final percent = trip.budget > 0 ? (spent / trip.budget) * 100 : 0.0;
  return ExpenseSummary(
    spent: _round(spent),
    percent: percent,
    alert: trip.budget > 0 && percent >= 80,
    remaining: _round(trip.budget - spent),
    byCategory: [for (final e in byCategory.entries) CategoryTotal(e.key, _round(e.value))]..sort((a, b) => b.total.compareTo(a.total)),
    byDay: [for (final e in byDay.entries) DayTotal(e.key, _round(e.value))]..sort((a, b) => a.date.compareTo(b.date)),
    balances: [for (final e in balances.entries) MemberBalance(e.key, nameOf(e.key), _round(e.value))],
    settlements: settlements,
  );
}
