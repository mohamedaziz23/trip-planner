import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/data/data_providers.dart';
import '../../core/db/local_db.dart';
import '../../core/models/trip.dart';
import '../../core/models/trip_docs.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../itinerary/web_tab_body.dart';
import 'budget_plan_card.dart';
import 'expense_charts.dart';
import 'expense_form.dart';
import 'expense_summary.dart';

IconData categoryIcon(String category) {
  switch (category) {
    case 'accommodation':
      return Icons.hotel_outlined;
    case 'transport':
      return Icons.directions_bus_outlined;
    case 'food':
      return Icons.restaurant_outlined;
    case 'activities':
      return Icons.local_activity_outlined;
    case 'shopping':
      return Icons.shopping_bag_outlined;
    case 'health':
      return Icons.local_hospital_outlined;
    default:
      return Icons.receipt_long_outlined;
  }
}

/// Budget tab of a trip: spending summary, charts, who owes whom and the expense list.
/// Port of `trip-planner-web/src/app/trips/[id]/expenses/page.tsx`.
class BudgetTab extends ConsumerStatefulWidget {
  const BudgetTab({super.key, required this.trip});

  final Trip trip;

  @override
  ConsumerState<BudgetTab> createState() => _BudgetTabState();
}

class _BudgetTabState extends ConsumerState<BudgetTab> {
  String _category = '';

  Trip get trip => widget.trip;

  @override
  void initState() {
    super.initState();
    // cache the exchange rates so offline estimates work later
    Future.microtask(_loadRates);
  }

  @override
  void didUpdateWidget(covariant BudgetTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trip.baseCurrency != trip.baseCurrency) Future.microtask(_loadRates);
  }

  Future<void> _loadRates() async {
    if (!mounted || !ref.read(onlineProvider)) return;
    await ref.read(syncProvider.notifier).loadRates(trip.baseCurrency);
  }

  Future<void> _delete(Expense e) async {
    final ok = await confirmDialog(context, title: 'Delete expense', message: 'Delete "${e.label}"?', confirmLabel: 'Delete', destructive: true);
    if (!ok) return;
    try {
      await ref.read(syncProvider.notifier).deleteDoc(Entity.expenses, trip.id, e.id);
      toast('Expense deleted');
    } catch (err) {
      toast(errorMessage(err), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(onlineProvider, (prev, online) {
      if (online && prev == false) _loadRates();
    });
    final expenses = ref.watch(expensesProvider(trip.id));

    if (isWebLayout(context)) {
      return expenses.when(
        loading: () => const LoadingBlock(),
        error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: () => ref.invalidate(expensesProvider(trip.id))),
        data: _webContent,
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showExpenseForm(context, trip),
        icon: const Icon(Icons.add),
        label: const Text('Add expense'),
      ),
      body: expenses.when(
        loading: () => const LoadingBlock(),
        error: (e, _) => ErrorBlock(message: errorMessage(e), onRetry: () => ref.invalidate(expensesProvider(trip.id))),
        data: (list) => _content(context, list),
      ),
    );
  }

  Widget _content(BuildContext context, List<Expense> list) {
    final summary = summarize(trip, list);
    final cur = trip.baseCurrency;
    final shown = _category.isEmpty ? list : list.where((e) => e.category == _category).toList();

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            if (summary.alert) ...[_AlertBanner(summary: summary), const SizedBox(height: 12)],
            _SummaryCard(trip: trip, summary: summary),
            if (trip.budgetPlan.isNotEmpty) ...[const SizedBox(height: 12), BudgetPlanCard(trip: trip, byCategory: summary.byCategory)],
            if (list.isNotEmpty) ...[
              const SizedBox(height: 12),
              _SettleCard(summary: summary, currency: cur),
              const SizedBox(height: 12),
              SectionCard(title: 'By category', child: CategoryChart(data: summary.byCategory, currency: cur)),
              const SizedBox(height: 12),
              SectionCard(title: 'By day', child: DailyChart(data: summary.byDay, currency: cur)),
            ],
            const SizedBox(height: 20),
            Row(children: [
              Expanded(child: Text('Expenses (${list.length})', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
              if (list.isNotEmpty)
                DropdownButton<String>(
                  value: _category,
                  underline: const SizedBox.shrink(),
                  style: const TextStyle(fontSize: 13, color: ink),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('All categories')),
                    for (final c in expenseCategories) DropdownMenuItem(value: c, child: Text(capitalize(c))),
                  ],
                  onChanged: (v) => setState(() => _category = v ?? ''),
                ),
            ]),
            const SizedBox(height: 8),
            if (list.isEmpty)
              Card(
                child: EmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'No expenses yet',
                  message: 'Log what you spend in any currency; it is converted to $cur with the day\'s exchange rate.',
                  action: FilledButton(onPressed: () => showExpenseForm(context, trip), child: const Text('Log the first expense')),
                ),
              )
            else if (shown.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No expenses in this category', style: TextStyle(color: muted))))
            else
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  for (var i = 0; i < shown.length; i++) ...[
                    if (i > 0) const Divider(),
                    _ExpenseTile(
                      expense: shown[i],
                      currency: cur,
                      onEdit: () => showExpenseForm(context, trip, initial: shown[i]),
                      onDelete: () => _delete(shown[i]),
                    ),
                  ],
                ]),
              ),
          ],
        ),
      ),
    );
  }

  /// PWA layout: alert, 3 cards (spent + settle up | by category | by day), header with the
  /// "Add expense" button, the expense list.
  Widget _webContent(List<Expense> list) {
    final summary = summarize(trip, list);
    final cur = trip.baseCurrency;
    final shown = _category.isEmpty ? list : list.where((e) => e.category == _category).toList();
    final desktop = isDesktopLayout(context);

    Widget chartCard(String title, Widget chart, bool empty) => SectionCard(
          title: title,
          child: empty ? const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: Text('No data yet', style: TextStyle(color: muted, fontSize: 14)))) : chart,
        );
    final spent = _SummaryCard(trip: trip, summary: summary, showSettle: true);
    final byCategory = chartCard('By category', CategoryChart(data: summary.byCategory, currency: cur), summary.byCategory.isEmpty);
    final byDay = chartCard('By day', DailyChart(data: summary.byDay, currency: cur), summary.byDay.isEmpty);

    final Widget cards = desktop
        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: spent),
            const SizedBox(width: 16),
            Expanded(child: byCategory),
            const SizedBox(width: 16),
            Expanded(child: byDay),
          ])
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            spent,
            const SizedBox(height: 16),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: byCategory),
              const SizedBox(width: 16),
              Expanded(child: byDay),
            ]),
          ]);

    return WebTabBody(
      children: [
        if (summary.alert) ...[_AlertBanner(summary: summary), const SizedBox(height: 24)],
        cards,
        if (trip.budgetPlan.isNotEmpty) ...[const SizedBox(height: 24), BudgetPlanCard(trip: trip, byCategory: summary.byCategory)],
        const SizedBox(height: 24),
        Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
          Text('Expenses (${list.length})', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600, color: ink)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 160,
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: line)),
              child: Semantics(
                label: 'Filter by category',
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: _category,
                    isExpanded: true,
                    isDense: true,
                    style: const TextStyle(fontSize: 12, color: ink),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('All categories')),
                      for (final c in expenseCategories) DropdownMenuItem(value: c, child: Text(capitalize(c))),
                    ],
                    onChanged: (v) => setState(() => _category = v ?? ''),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: webSmallButton, padding: const EdgeInsets.symmetric(horizontal: 14)),
              onPressed: () => showExpenseForm(context, trip),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add expense'),
            ),
          ]),
        ]),
        const SizedBox(height: 24),
        if (list.isEmpty)
          Card(
            child: EmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'No expenses yet',
              message: 'Log what you spend in any currency; it is converted to $cur with the day\'s exchange rate.',
              action: FilledButton(onPressed: () => showExpenseForm(context, trip), child: const Text('Log the first expense')),
            ),
          )
        else if (shown.isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No expenses in this category', style: TextStyle(color: muted))))
        else
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              for (var i = 0; i < shown.length; i++) ...[
                if (i > 0) const Divider(),
                _WebExpenseRow(
                  expense: shown[i],
                  currency: cur,
                  onEdit: () => showExpenseForm(context, trip, initial: shown[i]),
                  onDelete: () => _delete(shown[i]),
                ),
              ],
            ]),
          ),
      ],
    );
  }
}

class _AlertBanner extends StatelessWidget {
  const _AlertBanner({required this.summary});

  final ExpenseSummary summary;

  @override
  Widget build(BuildContext context) {
    final exceeded = summary.exceeded;
    final color = exceeded ? danger : warning;
    final text = '${exceeded ? 'Budget exceeded' : 'You have used more than 80% of the budget'} (${summary.percent.round()}%)';
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(children: [
          Icon(Icons.warning_amber_rounded, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600))),
        ]),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.trip, required this.summary, this.showSettle = false});

  final Trip trip;
  final ExpenseSummary summary;

  /// Web layout: "who owes whom" and the balances live inside this card (like the PWA).
  final bool showSettle;

  @override
  Widget build(BuildContext context) {
    final cur = trip.baseCurrency;
    final pct = summary.percent;
    final barColor = pct >= 100 ? danger : (pct >= 80 ? warning : brand);
    return SectionCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Spent', style: TextStyle(color: muted, fontSize: 13)),
        Text(formatMoney(summary.spent, cur), style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        if (trip.budget > 0) ...[
          Semantics(
            label: 'Budget used',
            value: '${pct.round()}%',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: (pct / 100).clamp(0.0, 1.0),
                minHeight: 12,
                backgroundColor: line,
                valueColor: AlwaysStoppedAnimation(barColor),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 2, children: [
            Text('${pct.round()}% of ${formatMoney(trip.budget, cur)}', style: const TextStyle(color: muted, fontSize: 13)),
            Text(
              summary.remaining >= 0 ? '${formatMoney(summary.remaining, cur)} left' : '${formatMoney(-summary.remaining, cur)} over budget',
              style: TextStyle(color: summary.remaining >= 0 ? muted : danger, fontSize: 13, fontWeight: summary.remaining >= 0 ? FontWeight.w400 : FontWeight.w600),
            ),
          ]),
        ] else
          const Text('No budget set - add one in the trip settings.', style: TextStyle(color: muted, fontSize: 13)),
        if (showSettle && (summary.settlements.isNotEmpty || summary.balances.isNotEmpty)) ...[
          const Divider(height: 36),
          const Text('Who owes whom', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
          const SizedBox(height: 8),
          _SettleBody(summary: summary, currency: cur),
        ],
      ]),
    );
  }
}

class _SettleCard extends StatelessWidget {
  const _SettleCard({required this.summary, required this.currency});

  final ExpenseSummary summary;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return SectionCard(title: 'Who owes whom', child: _SettleBody(summary: summary, currency: currency));
  }
}

class _SettleBody extends StatelessWidget {
  const _SettleBody({required this.summary, required this.currency});

  final ExpenseSummary summary;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (summary.settlements.isEmpty)
          const Row(children: [
            Icon(Icons.check_circle_outline, size: 18, color: brand),
            SizedBox(width: 8),
            Expanded(child: Text('Everyone is settled up.', style: TextStyle(fontSize: 14))),
          ])
        else
          for (final s in summary.settlements)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                const Icon(Icons.arrow_forward, size: 16, color: muted, semanticLabel: 'pays'),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: s.from, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const TextSpan(text: ' pays '),
                    TextSpan(text: s.to, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ])),
                ),
                const SizedBox(width: 8),
                Text(formatMoney(s.amount, currency), style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
        if (summary.balances.isNotEmpty) ...[
          const Divider(height: 24),
          const Text('Balances', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          const SizedBox(height: 4),
          for (final b in summary.balances)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Text(b.name, style: const TextStyle(fontSize: 14))),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    b.balance.abs() < 0.01 ? 'settled' : (b.balance > 0 ? 'is owed ${formatMoney(b.balance, currency)}' : 'owes ${formatMoney(-b.balance, currency)}'),
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 13, color: b.balance.abs() < 0.01 ? muted : (b.balance > 0 ? brand : danger), fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),
        ],
    ]);
  }
}

class _ExpenseTile extends StatelessWidget {
  const _ExpenseTile({required this.expense, required this.currency, required this.onEdit, required this.onDelete});

  final Expense expense;
  final String currency;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final e = expense;
    final foreign = e.currency != currency;
    return InkWell(
      onTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: brandLight, borderRadius: BorderRadius.circular(10)),
              child: Icon(categoryIcon(e.category), size: 20, color: brandDark, semanticLabel: capitalize(e.category)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                const SizedBox(height: 2),
                Text('${formatDate(e.date)} · ${capitalize(e.category)} · paid by ${e.paidBy.name}', style: const TextStyle(color: muted, fontSize: 12)),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(formatMoney(e.amountInBase, currency), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              if (foreign) Text(formatMoney(e.amount, e.currency), style: const TextStyle(color: muted, fontSize: 12)),
              if (e.pendingConversion && foreign) const Padding(padding: EdgeInsets.only(top: 2), child: TagBadge('estimated', color: warning)),
            ]),
            PopupMenuButton<String>(
              tooltip: 'Actions for ${e.label}',
              onSelected: (v) => v == 'edit' ? onEdit() : onDelete(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ]),
          if (e.receiptUrl != null)
            Padding(
              padding: const EdgeInsets.only(left: 50, top: 8, right: 10),
              child: Semantics(
                button: true,
                label: 'View receipt',
                child: GestureDetector(
                  onTap: () => _showReceipt(context, e.receiptUrl),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    NetImage(e.receiptUrl, width: 48, height: 48, radius: 8),
                    const SizedBox(width: 8),
                    const Text('Receipt', style: TextStyle(color: muted, fontSize: 12)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

void _showReceipt(BuildContext context, String? url) => showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: InteractiveViewer(child: NetImage(url, fit: BoxFit.contain))),
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Close')),
        ]),
      ),
    );

/// One expense as a row of the PWA list: label (+ receipt link), meta line, amounts, edit / delete buttons.
class _WebExpenseRow extends StatelessWidget {
  const _WebExpenseRow({required this.expense, required this.currency, required this.onEdit, required this.onDelete});

  final Expense expense;
  final String currency;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final e = expense;
    final foreign = e.currency != currency;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: brandLight, borderRadius: BorderRadius.circular(10)),
          child: Icon(categoryIcon(e.category), size: 18, color: brandDark, semanticLabel: capitalize(e.category)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(e.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14))),
              if (e.receiptUrl != null)
                IconButton(
                  tooltip: 'View receipt',
                  onPressed: () => _showReceipt(context, e.receiptUrl),
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.receipt_long_outlined, size: 15, color: muted),
                ),
            ]),
            Text('${formatDate(e.date)} · ${capitalize(e.category)} · paid by ${e.paidBy.name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: muted, fontSize: 12)),
          ]),
        ),
        const SizedBox(width: 12),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(formatMoney(e.amountInBase, currency), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
          if (foreign)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text(formatMoney(e.amount, e.currency), style: const TextStyle(color: muted, fontSize: 12)),
              if (e.pendingConversion) const Padding(padding: EdgeInsets.only(left: 6), child: TagBadge('estimate', color: warning)),
            ]),
        ]),
        const SizedBox(width: 4),
        IconButton(tooltip: 'Edit ${e.label}', onPressed: onEdit, visualDensity: VisualDensity.compact, icon: const Icon(Icons.edit_outlined, size: 18, color: muted)),
        IconButton(tooltip: 'Delete ${e.label}', onPressed: onDelete, visualDensity: VisualDensity.compact, icon: const Icon(Icons.delete_outline, size: 18, color: muted)),
      ]),
    );
  }
}
