import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/access/app_access.dart';
import '../../../core/theme/app_theme.dart';
import '../../../features/products/providers/product_provider.dart';
import '../../../providers/current_role_provider.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/shared/app_bar_actions.dart';
import '../../../widgets/shared/app_shell.dart';
import '../../../widgets/shared/paged_list_view.dart';
import '../providers/inventory_provider.dart';
import '../providers/warehouse_provider.dart';
import '../widgets/transaction_card.dart';

class InventoryTransactionsScreen extends ConsumerWidget {
  const InventoryTransactionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canAdd = ref.watch(canProvider(AppAction.moveStock));
    final transactionsAsync = ref.watch(inventoryTransactionsListProvider);
    final warehousesAsync = ref.watch(warehousesListProvider);
    final productsAsync = ref.watch(allProductsProvider);
    final filter = ref.watch(transactionFilterProvider);
    final theme = Theme.of(context);

    return AppShell(
      currentRoute: '/inventory/transactions',
      child: Scaffold(
        appBar: AppBar(
          title: Text('transactions'.tr()),
          automaticallyImplyLeading: false,
          leading: pageLeading(context),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'refresh'.tr(),
              onPressed: () =>
                  ref.invalidate(inventoryTransactionsListProvider),
            ),
            const AppBarActions(),
          ],
        ),
        floatingActionButton: !canAdd ? null : FloatingActionButton.extended(
          onPressed: () => context.push('/inventory/transactions/new'),
          icon: const Icon(Icons.add),
          label: Text('add_transaction'.tr()),
        ),
        body: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(inventoryTransactionsListProvider);
          },
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    warehousesAsync.when(
                      data: (warehouses) => _TypeFilter(
                        value: filter.transactionType,
                        onChanged: (value) {
                          ref.read(transactionFilterProvider.notifier).state =
                              value == null
                                  ? filter.copyWith(clearType: true)
                                  : filter.copyWith(transactionType: value);
                        },
                      ),
                      loading: () => const SizedBox.shrink(),
                      error: (_, __) => const SizedBox.shrink(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: transactionsAsync.when(
                    data: (transactions) {
                      if (transactions.isEmpty) {
                        return EmptyStateWidget(
                          icon: Icons.swap_horiz,
                          title: 'no_transactions'.tr(),
                          subtitle: 'no_transactions_subtitle'.tr(),
                          actionLabel: canAdd ? 'add_transaction'.tr() : null,
                          onAction: () =>
                              context.push('/inventory/transactions/new'),
                        );
                      }

                      final productsMap = {
                        for (final p in (productsAsync.valueOrNull ?? []))
                          p.id: p,
                      };
                      final warehousesMap = {
                        for (final w in (warehousesAsync.valueOrNull ?? []))
                          w.id: w.name,
                      };

                      return PagedListView(
                        hasMore: ref.read(inventoryTransactionsListProvider.notifier).hasMore,
                        onLoadMore: ref.read(inventoryTransactionsListProvider.notifier).loadMore,
                        itemCount: transactions.length,
                        itemBuilder: (context, index) {
                          final tx = transactions[index];
                          final product = productsMap[tx.productId];
                          if (product == null) return const SizedBox.shrink();

                          return TransactionCard(
                            productName: product.name,
                            productCode: product.productCode,
                            warehouseName: warehousesMap[tx.warehouseId] ?? '-',
                            transactionType: tx.transactionType,
                            quantity: tx.quantity,
                            unit: product.unit,
                            createdAt: tx.createdAt,
                          );
                        },
                      );
                    },
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, _) => Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline,
                              size: 48, color: AppColors.error),
                          const SizedBox(height: 12),
                          Text('error_label'.tr(args: [error.toString()])),
                          const SizedBox(height: 12),
                          ElevatedButton(
                            onPressed: () => ref
                                .invalidate(inventoryTransactionsListProvider),
                            child: Text('retry'.tr()),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TypeFilter extends StatelessWidget {
  final String? value;
  final ValueChanged<String?> onChanged;

  const _TypeFilter({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final options = <MapEntry<String, String?>>[
      MapEntry('all'.tr(), null),
      MapEntry('in'.tr(), 'in'),
      MapEntry('out'.tr(), 'out'),
      MapEntry('adjustment'.tr(), 'adjustment'),
    ];

    final currentLabel = options
        .firstWhere((e) => e.value == value, orElse: () => options.first)
        .key;

    // 👇 لون افتراضي للفلتر (غامق في الدارك وأبيض في اللايت)
    final bgColor = isDark ? theme.cardColor : AppColors.surfaceLight;
    final textColor = isDark ? Colors.white70 : AppColors.textPrimaryLight;
    final borderColor = isDark ? Colors.white12 : AppColors.borderLight;

    return PopupMenuButton<String?>(
      tooltip: 'transaction_type'.tr(),
      onSelected: onChanged,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          // 👇 التعديل هنا
          color: value != null
              ? theme.colorScheme.primary.withValues(alpha: 0.15)
              : bgColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: value != null
                ? theme.colorScheme.primary
                : borderColor,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${'transaction_type'.tr()}:',
              style: TextStyle(
                color: value != null ? theme.colorScheme.primary : textColor,
                fontSize: 13,
              ),
            ),
            const SizedBox(width: 4),
            Text(
              currentLabel,
              style: TextStyle(
                color: value != null ? theme.colorScheme.primary : textColor,
                fontSize: 13,
                fontWeight: value != null ? FontWeight.bold : FontWeight.normal,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.arrow_drop_down,
              size: 18,
              color: value != null ? theme.colorScheme.primary : textColor,
            ),
          ],
        ),
      ),
      itemBuilder: (context) => options
          .map(
            (e) => PopupMenuItem<String?>(
              value: e.value,
              child: Row(
                children: [
                  if (e.value == value)
                    Icon(Icons.check, size: 18, color: theme.colorScheme.primary)
                  else
                    const SizedBox(width: 18),
                  const SizedBox(width: 8),
                  Text(e.key),
                ],
              ),
            ),
          )
          .toList(),
    );
  }
}