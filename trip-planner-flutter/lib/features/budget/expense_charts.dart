import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ui/theme.dart';
import '../../core/util/format.dart';
import 'expense_summary.dart';

/// Colours of the PWA's expense charts.
const chartPalette = [
  Color(0xFF0F766E),
  Color(0xFFB45309),
  Color(0xFF7C3AED),
  Color(0xFFBE123C),
  Color(0xFF1D4ED8),
  Color(0xFF15803D),
  Color(0xFF6B7280),
];

Color chartColor(int index) => chartPalette[index % chartPalette.length];

/// Donut chart of the spending by category, with a text legend (amounts and shares).
class CategoryChart extends StatelessWidget {
  const CategoryChart({super.key, required this.data, required this.currency});

  final List<CategoryTotal> data;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final total = data.fold<double>(0, (s, d) => s + d.total);
    final description = 'Spending by category: ${data.map((d) => '${capitalize(d.category)} ${formatMoney(d.total, currency)}').join(', ')}';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(
        label: description,
        child: ExcludeSemantics(
          child: SizedBox(
            height: 200,
            child: PieChart(
              PieChartData(
                sectionsSpace: 2,
                centerSpaceRadius: 50,
                sections: [
                  for (var i = 0; i < data.length; i++)
                    PieChartSectionData(
                      value: data[i].total <= 0 ? 0.0001 : data[i].total,
                      color: chartColor(i),
                      radius: 34,
                      showTitle: false,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      for (var i = 0; i < data.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: chartColor(i), borderRadius: BorderRadius.circular(3)),
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(capitalize(data[i].category), style: const TextStyle(fontSize: 13))),
            if (total > 0) Text('${(data[i].total / total * 100).round()}%  ', style: const TextStyle(fontSize: 12, color: muted)),
            Text(formatMoney(data[i].total, currency), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ]),
        ),
    ]);
  }
}

/// Bar chart of the spending per day; scrolls horizontally when the trip is long.
class DailyChart extends StatelessWidget {
  const DailyChart({super.key, required this.data, required this.currency});

  final List<DayTotal> data;
  final String currency;

  String _label(String date) => formatDate(DateTime.tryParse('${date}T00:00:00.000Z'), pattern: 'd MMM');

  @override
  Widget build(BuildContext context) {
    final description = 'Spending by day: ${data.map((d) => '${_label(d.date)} ${formatMoney(d.total, currency)}').join(', ')}';
    final maxY = data.fold<double>(0, (m, d) => d.total > m ? d.total : m);
    final compact = NumberFormat.compact();
    return LayoutBuilder(builder: (context, constraints) {
      final needed = data.length * 52.0 + 48;
      final width = needed > constraints.maxWidth ? needed : constraints.maxWidth;
      final chart = SizedBox(
        width: width,
        height: 220,
        child: BarChart(
          BarChartData(
            maxY: maxY <= 0 ? 1 : maxY * 1.15,
            alignment: BarChartAlignment.spaceAround,
            gridData: const FlGridData(drawVerticalLine: false, getDrawingHorizontalLine: _gridLine),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 44,
                  getTitlesWidget: (value, meta) => value == meta.max
                      ? const SizedBox.shrink()
                      : SideTitleWidget(meta: meta, child: Text(compact.format(value), style: const TextStyle(fontSize: 11, color: muted))),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 28,
                  getTitlesWidget: (value, meta) {
                    final i = value.toInt();
                    if (i < 0 || i >= data.length || value != i.toDouble()) return const SizedBox.shrink();
                    return SideTitleWidget(meta: meta, child: Text(_label(data[i].date), style: const TextStyle(fontSize: 11, color: muted)));
                  },
                ),
              ),
            ),
            barTouchData: BarTouchData(
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => ink,
                getTooltipItem: (group, groupIndex, rod, rodIndex) => BarTooltipItem(
                  '${_label(data[group.x].date)}\n${formatMoney(rod.toY, currency)}',
                  const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < data.length; i++)
                BarChartGroupData(x: i, barRods: [
                  BarChartRodData(toY: data[i].total, color: brand, width: 22, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
                ]),
            ],
          ),
        ),
      );
      return Semantics(
        label: description,
        child: ExcludeSemantics(
          child: width > constraints.maxWidth ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: chart) : chart,
        ),
      );
    });
  }
}

FlLine _gridLine(double value) => const FlLine(color: line, strokeWidth: 1, dashArray: [4, 4]);
