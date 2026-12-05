import 'package:material_ui/material_ui.dart';

import '../../core/models/trip.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/format.dart';
import 'expense_summary.dart';

/// Planned spending per category (from the AI plan) against what was actually spent.
class BudgetPlanCard extends StatelessWidget {
  const BudgetPlanCard({super.key, required this.trip, required this.byCategory});

  final Trip trip;
  final List<CategoryTotal> byCategory;

  @override
  Widget build(BuildContext context) {
    final plan = trip.budgetPlan;
    if (plan.isEmpty) return const SizedBox.shrink();
    final spent = {for (final c in byCategory) c.category: c.total};
    final rows = plan.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final cur = trip.baseCurrency;
    return SectionCard(
      title: 'Planned budget',
      subtitle: 'Suggested by the AI. Compare it with what you really spend.',
      child: Column(children: [
        for (final e in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: _row(e.key, spent[e.key] ?? 0, e.value, cur),
          ),
      ]),
    );
  }

  Widget _row(String category, double spent, double planned, String cur) {
    final over = spent > planned;
    final ratio = planned <= 0 ? 0.0 : (spent / planned).clamp(0.0, 1.0);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(capitalize(category), style: const TextStyle(fontWeight: FontWeight.w600))),
        Text(
          '${formatMoney(spent, cur)} / ${formatMoney(planned, cur)}',
          style: TextStyle(fontSize: 13, color: over ? danger : muted, fontWeight: over ? FontWeight.w700 : FontWeight.w400),
        ),
      ]),
      const SizedBox(height: 4),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(value: ratio, minHeight: 6, backgroundColor: line, color: over ? danger : brand),
      ),
    ]);
  }
}
