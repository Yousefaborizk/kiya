import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/shared/page_parts.dart';
import '../../../widgets/shared/paged_list_view.dart';
import '../providers/finance_providers.dart';
import 'money_filter_bar.dart';

/// Every payment received, newest first. A payment opens its invoice.
class PaymentsScreen extends ConsumerWidget {
  const PaymentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(paymentFilterProvider);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return AppPage(
      route: '/payments',
      title: 'nav_payments'.tr(),
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'refresh'.tr(),
          onPressed: () => ref.invalidate(allPaymentsProvider),
        ),
      ],
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MoneyFilterBar(
              filter: filter,
              onChanged: (f) =>
                  ref.read(paymentFilterProvider.notifier).state = f,
            ),
            const SizedBox(height: 12),
            Expanded(
              child: AsyncBody(
                value: ref.watch(allPaymentsProvider),
                onRetry: () => ref.invalidate(allPaymentsProvider),
                builder: (payments) => payments.isEmpty
                    ? EmptyStateWidget(
                        icon: Icons.payments_outlined,
                        title: 'no_payments'.tr(),
                        subtitle: 'payments_empty_hint'.tr(),
                      )
                    : PagedListView(
                        itemCount: payments.length,
                        hasMore: ref.read(allPaymentsProvider.notifier).hasMore,
                        onLoadMore:
                            ref.read(allPaymentsProvider.notifier).loadMore,
                        itemBuilder: (context, i) {
                          final p = payments[i];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              onTap: () =>
                                  context.push('/sales/${p.invoiceId}'),
                              leading: const Icon(Icons.south_west,
                                  color: AppColors.success),
                              title: Text(
                                p.customerName ?? p.invoiceNumber ?? '-',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                [
                                  formatDate(p.date),
                                  if (p.method != null) p.method!.tr(),
                                  if (p.invoiceNumber != null) p.invoiceNumber!,
                                  if ((p.reference ?? '').isNotEmpty)
                                    p.reference!,
                                ].join('  •  '),
                                style: TextStyle(fontSize: 12, color: muted),
                              ),
                              trailing: Text(
                                formatMoney(p.amount),
                                style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.bold),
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
