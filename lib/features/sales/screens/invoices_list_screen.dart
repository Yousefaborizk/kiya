import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/access/app_access.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../providers/current_role_provider.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/shared/app_bar_actions.dart';
import '../../../widgets/shared/app_shell.dart';
import '../../../widgets/shared/page_parts.dart';
import '../../../widgets/shared/paged_list_view.dart';
import '../models/invoice_model.dart';
import '../providers/sales_provider.dart';

class InvoicesListScreen extends ConsumerWidget {
  const InvoicesListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canAdd = ref.watch(canProvider(AppAction.createInvoices));
    final invoicesAsync = ref.watch(invoicesListProvider);

    return AppShell(
      currentRoute: '/sales',
      child: Scaffold(
        appBar: AppBar(
          title: Text('invoices'.tr()),
          automaticallyImplyLeading: false,
          leading: pageLeading(context),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'refresh'.tr(),
              onPressed: () => ref.invalidate(invoicesListProvider),
            ),
            const AppBarActions(),
          ],
        ),
        floatingActionButton: !canAdd
            ? null
            : FloatingActionButton.extended(
                onPressed: () => context.push('/sales/new'),
                icon: const Icon(Icons.add),
                label: Text('add_invoice'.tr()),
              ),
        body: Column(
          children: [
            const _InvoiceFilterBar(),
            Expanded(
                child: invoicesAsync.when(
              data: (invoices) {
                final filter = ref.read(invoiceFilterProvider);
                if (invoices.isEmpty &&
                    (filter.status != null || filter.search.isNotEmpty)) {
                  return EmptyStateWidget(
                    icon: Icons.search_off,
                    title: 'no_results'.tr(),
                  );
                }
                if (invoices.isEmpty) {
                  return EmptyStateWidget(
                    icon: Icons.receipt_long_outlined,
                    title: 'no_invoices'.tr(),
                    subtitle: 'no_invoices_subtitle'.tr(),
                    actionLabel: canAdd ? 'add_invoice'.tr() : null,
                    onAction: () => context.push('/sales/new'),
                  );
                }
                return PagedListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                  hasMore: ref.read(invoicesListProvider.notifier).hasMore,
                  onLoadMore: ref.read(invoicesListProvider.notifier).loadMore,
                  itemCount: invoices.length,
                  itemBuilder: (context, index) {
                    final invoice = invoices[index];
                    return _InvoiceCard(invoice: invoice);
                  },
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorState(
                  error: e,
                  onRetry: () => ref.invalidate(invoicesListProvider)),
            )),
          ],
        ),
      ),
    );
  }
}

class _InvoiceFilterBar extends ConsumerStatefulWidget {
  const _InvoiceFilterBar();

  @override
  ConsumerState<_InvoiceFilterBar> createState() => _InvoiceFilterBarState();
}

class _InvoiceFilterBarState extends ConsumerState<_InvoiceFilterBar> {
  late final _search =
      TextEditingController(text: ref.read(invoiceFilterProvider).search);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(invoiceFilterProvider);
    void set(InvoiceFilter f) =>
        ref.read(invoiceFilterProvider.notifier).state = f;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        children: [
          TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: 'search_invoice_hint'.tr(),
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: (v) =>
                set(InvoiceFilter(status: filter.status, search: v)),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final status in const [
                  null,
                  'issued',
                  'partially_paid',
                  'paid',
                  'cancelled',
                ])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(
                          (status == null ? 'all' : 'status_$status').tr()),
                      selected: filter.status == status,
                      onSelected: (_) => set(
                          InvoiceFilter(status: status, search: filter.search)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _InvoiceCard extends StatelessWidget {
  final InvoiceModel invoice;
  const _InvoiceCard({required this.invoice});

  Color _statusColor() {
    switch (invoice.status) {
      case 'paid':
        return AppColors.success;
      case 'partially_paid':
        return AppColors.warning;
      case 'cancelled':
        return AppColors.error;
      default:
        return AppColors.info;
    }
  }

  String _statusLabel() {
    switch (invoice.status) {
      case 'draft':
        return 'status_draft'.tr();
      case 'issued':
        return 'status_issued'.tr();
      case 'paid':
        return 'status_paid'.tr();
      case 'partially_paid':
        return 'status_partially_paid'.tr();
      case 'cancelled':
        return 'status_cancelled'.tr();
      default:
        return invoice.status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: _statusColor().withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(Icons.receipt_long, color: _statusColor()),
        ),
        title: Text(
          invoice.invoiceNumber ?? '-',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (invoice.customerName != null) Text(invoice.customerName!),
            Text(
              formatMoney(invoice.total),
              style: TextStyle(
                color: isDark ? Colors.white : AppColors.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: _statusColor().withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            _statusLabel(),
            style: TextStyle(
              color: _statusColor(),
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        onTap: () => context.push('/sales/${invoice.id}'),
      ),
    );
  }
}
