import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';
import '../data/finance_service.dart';

const paymentMethods = ['cash', 'card', 'bank_transfer'];

/// Date range, payment method, and optionally the expense account.
class MoneyFilterBar extends StatelessWidget {
  final MoneyFilter filter;
  final ValueChanged<MoneyFilter> onChanged;
  final Map<String, String>? accounts;

  const MoneyFilterBar({
    super.key,
    required this.filter,
    required this.onChanged,
    this.accounts,
  });

  Future<void> _pickDates(BuildContext context) async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2015),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: filter.from != null && filter.to != null
          ? DateTimeRange(start: filter.from!, end: filter.to!)
          : null,
    );
    if (range != null) onChanged(filter.withDates(range.start, range.end));
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ActionChip(
          avatar: const Icon(Icons.date_range, size: 18),
          label: Text(filter.from == null
              ? 'filter_all_dates'.tr()
              : '${formatDate(filter.from!)}  –  ${formatDate(filter.to!)}'),
          onPressed: () => _pickDates(context),
        ),
        for (final m in paymentMethods)
          FilterChip(
            label: Text(m.tr()),
            selected: filter.method == m,
            onSelected: (on) => onChanged(filter.withMethod(on ? m : null)),
          ),
        if (accounts != null && accounts!.isNotEmpty)
          PopupMenuButton<String>(
            tooltip: 'expense_account'.tr(),
            onSelected: (v) => onChanged(filter.withAccount(v)),
            itemBuilder: (_) => [
              for (final a in accounts!.entries)
                PopupMenuItem(value: a.key, child: Text(a.value)),
            ],
            // The menu button takes the tap, so the chip only shows the choice.
            child: IgnorePointer(
              child: FilterChip(
                avatar: const Icon(Icons.category_outlined, size: 18),
                label:
                    Text(accounts![filter.accountId] ?? 'expense_account'.tr()),
                selected: filter.accountId != null,
                showCheckmark: false,
                onSelected: (_) {},
              ),
            ),
          ),
        if (!filter.isEmpty)
          TextButton.icon(
            onPressed: () => onChanged(const MoneyFilter()),
            icon: const Icon(Icons.clear, size: 16),
            label: Text('clear_filters'.tr()),
          ),
      ],
    );
  }
}
