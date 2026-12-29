import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/access/app_access.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../providers/current_role_provider.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/shared/page_parts.dart';
import '../../../widgets/shared/paged_list_view.dart';
import '../../accounting/providers/accounting_provider.dart';
import '../../dashboard/dashboard_data.dart';
import '../data/finance_service.dart';
import '../providers/finance_providers.dart';
import 'money_filter_bar.dart';

/// Refreshes everything an expense shows up in.
void refreshAfterExpense(WidgetRef ref) {
  ref.invalidate(expensesProvider);
  ref.invalidate(journalEntriesListProvider);
  ref.invalidate(dashboardProvider);
}

class ExpensesScreen extends ConsumerWidget {
  const ExpensesScreen({super.key});

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    ExpenseModel expense,
  ) async {
    final confirmed = await confirmAction(
      context,
      title: 'confirm_delete'.tr(),
      message: 'expense_delete_confirm'
          .tr(args: [expense.description, formatMoney(expense.amount)]),
      action: 'delete'.tr(),
    );
    if (!confirmed) return;
    try {
      await ref.read(financeServiceProvider).deleteExpense(expense.id);
      refreshAfterExpense(ref);
      if (context.mounted) showMessage(context, 'expense_deleted'.tr());
    } catch (e) {
      if (context.mounted) showMessage(context, errorText(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(expenseFilterProvider);
    final canCreate = ref.watch(canProvider(AppAction.createExpenses));
    final canEdit = ref.watch(canProvider(AppAction.editExpenses));
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    void add() => context.push('/expenses/new');

    return AppPage(
      route: '/expenses',
      title: 'nav_expenses'.tr(),
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'refresh'.tr(),
          onPressed: () => ref.invalidate(expensesProvider),
        ),
      ],
      fab: canCreate
          ? FloatingActionButton.extended(
              onPressed: add,
              icon: const Icon(Icons.add),
              label: Text('expense_add'.tr()),
            )
          : null,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MoneyFilterBar(
              filter: filter,
              accounts: {
                for (final a
                    in ref.watch(expenseAccountsProvider).valueOrNull ?? [])
                  a.id: a.name,
              },
              onChanged: (f) =>
                  ref.read(expenseFilterProvider.notifier).state = f,
            ),
            const SizedBox(height: 12),
            Expanded(
              child: AsyncBody(
                value: ref.watch(expensesProvider),
                onRetry: () => ref.invalidate(expensesProvider),
                builder: (expenses) => expenses.isEmpty
                    ? EmptyStateWidget(
                        icon: Icons.receipt_outlined,
                        title: 'expenses_empty'.tr(),
                        subtitle: 'expenses_empty_hint'.tr(),
                        actionLabel: canCreate ? 'expense_add'.tr() : null,
                        onAction: canCreate ? add : null,
                      )
                    : PagedListView(
                        itemCount: expenses.length,
                        hasMore: ref.read(expensesProvider.notifier).hasMore,
                        onLoadMore:
                            ref.read(expensesProvider.notifier).loadMore,
                        itemBuilder: (context, i) {
                          final e = expenses[i];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              onTap: canEdit
                                  ? () => context.push('/expenses/${e.id}/edit')
                                  : null,
                              leading: const Icon(Icons.north_east,
                                  color: AppColors.error),
                              title: Text(e.description,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600)),
                              subtitle: Text(
                                [
                                  formatDate(e.date),
                                  if (e.accountName != null) e.accountName!,
                                  e.paymentMethod.tr(),
                                ].join('  •  '),
                                style: TextStyle(fontSize: 12, color: muted),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    formatMoney(e.amount),
                                    style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  if (canEdit)
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline,
                                          size: 20),
                                      tooltip: 'delete'.tr(),
                                      onPressed: () => _delete(context, ref, e),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
