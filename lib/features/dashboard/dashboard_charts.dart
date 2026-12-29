import 'dart:math';

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/utils/formatters.dart';
import 'dashboard_data.dart';

/// Chart colours, checked for contrast and for colour-blind readers against the
/// card colour of each mode.
class ChartColors {
  static Color income(BuildContext c) =>
      _dark(c) ? const Color(0xFF3987E5) : const Color(0xFF2A78D6);
  static Color spending(BuildContext c) =>
      _dark(c) ? const Color(0xFFD95926) : const Color(0xFFEB6834);
  static bool _dark(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark;
}

String monthLabel(BuildContext context, DateTime month) =>
    DateFormat.MMM(context.locale.languageCode).format(month);

/// Revenue beside expenses for each month, or only sales for a role that may
/// not see the accounts.
class MonthlyChart extends StatelessWidget {
  final List<DashboardMonth> months;
  final bool showsFinance;

  const MonthlyChart({
    super.key,
    required this.months,
    required this.showsFinance,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 11, color: scheme.onSurfaceVariant);
    final income = ChartColors.income(context);
    final spending = ChartColors.spending(context);

    List<double> values(DashboardMonth m) =>
        showsFinance ? [m.revenue ?? 0, m.expenses ?? 0] : [m.sales];
    final labels =
        showsFinance ? ['revenue'.tr(), 'expenses'.tr()] : ['nav_sales'.tr()];
    final all = months.expand(values);
    final top = all.fold<double>(0, max);
    final bottom = all.fold<double>(0, min);
    final step = _niceStep(max(top, -bottom) / 4);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showsFinance) ...[
          Wrap(spacing: 20, children: [
            _Legend(color: income, label: labels[0]),
            _Legend(color: spending, label: labels[1]),
          ]),
          const SizedBox(height: 16),
        ],
        SizedBox(
          height: 240,
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: BarChart(
              BarChartData(
                minY: bottom < 0 ? (bottom / step).floor() * step : 0,
                maxY: max(1, (top / step).ceil()) * step,
                alignment: BarChartAlignment.spaceAround,
                borderData: FlBorderData(show: false),
                gridData: FlGridData(
                  drawVerticalLine: false,
                  horizontalInterval: step,
                  getDrawingHorizontalLine: (_) => FlLine(
                      color: scheme.outline.withValues(alpha: 0.5),
                      strokeWidth: 1),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 44,
                      interval: step,
                      getTitlesWidget: (v, meta) => SideTitleWidget(
                        meta: meta,
                        child: Text(formatCompact(v), style: muted),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      getTitlesWidget: (v, meta) {
                        final i = v.toInt();
                        // Twelve names do not fit side by side on a phone.
                        final skip = months.length > 6 &&
                            MediaQuery.sizeOf(context).width < 600 &&
                            i.isOdd;
                        if (skip) return const SizedBox.shrink();
                        return SideTitleWidget(
                          meta: meta,
                          child: Text(monthLabel(context, months[i].month),
                              style: muted),
                        );
                      },
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    getTooltipColor: (_) => scheme.inverseSurface,
                    getTooltipItem: (group, _, rod, rodIndex) => BarTooltipItem(
                      '${monthLabel(context, months[group.x].month)}\n',
                      TextStyle(color: scheme.onInverseSurface, fontSize: 11),
                      children: [
                        TextSpan(
                          text: '${labels[rodIndex]}: ${formatMoney(rod.toY)}',
                          style: TextStyle(
                              color: scheme.onInverseSurface,
                              fontWeight: FontWeight.bold,
                              fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
                barGroups: [
                  for (final (i, m) in months.indexed)
                    BarChartGroupData(
                      x: i,
                      barsSpace: 2,
                      barRods: [
                        for (final (j, v) in values(m).indexed)
                          BarChartRodData(
                            toY: v,
                            width: months.length > 6 ? 9 : 16,
                            color: j == 0 ? income : spending,
                            borderRadius: v < 0
                                ? const BorderRadius.vertical(
                                    bottom: Radius.circular(4))
                                : const BorderRadius.vertical(
                                    top: Radius.circular(4)),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  static double _niceStep(double raw) {
    if (raw <= 0) return 1;
    final power = pow(10, (log(raw) / ln10).floor()).toDouble();
    for (final m in [1, 2, 2.5, 5]) {
      if (raw <= m * power) return m * power;
    }
    return 10 * power;
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  const _Legend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(3)),
          ),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 12)),
        ],
      );
}

/// Names with a bar whose length is their share of the first one.
class RankedBars extends StatelessWidget {
  final List<RankedItem> items;
  final ValueChanged<RankedItem>? onTap;

  const RankedBars({super.key, required this.items, this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = ChartColors.income(context);
    final largest = items.fold<double>(0, (m, i) => max(m, i.total));
    return Column(
      children: [
        for (final item in items)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap == null ? null : () => onTap!(item),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(item.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(width: 12),
                      Text(formatMoney(item.total),
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FractionallySizedBox(
                      widthFactor: largest <= 0
                          ? 0
                          : (item.total / largest).clamp(0.0, 1.0),
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius:
                              const BorderRadiusDirectional.horizontal(
                                  end: Radius.circular(4)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
