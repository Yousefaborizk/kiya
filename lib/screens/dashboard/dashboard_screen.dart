import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/access/app_access.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../features/dashboard/dashboard_charts.dart';
import '../../features/dashboard/dashboard_data.dart';
import '../../providers/current_role_provider.dart';
import '../../widgets/shared/page_parts.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage(
      route: '/dashboard',
      title: 'dashboard'.tr(),
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'refresh'.tr(),
          onPressed: () => ref.invalidate(dashboardProvider),
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(dashboardProvider.future),
        child: PageColumn(
          maxWidth: 1280,
          children: [
            const _Welcome(),
            const SizedBox(height: 16),
            ref.watch(dashboardProvider).when(
                  skipLoadingOnReload: true,
                  data: (data) => _Overview(data: data),
                  loading: () => const Padding(
                    padding: EdgeInsets.all(64),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (e, _) => ErrorState(
                    error: e,
                    onRetry: () => ref.invalidate(dashboardProvider),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _Welcome extends ConsumerWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(currentProfileProvider).valueOrNull?.fullName ?? '';
    final actions = [
      (AppAction.createInvoices, 'add_invoice', Icons.receipt_long, '/sales/new'),
      (AppAction.editCustomers, 'add_customer', Icons.person_add_alt, '/sales/customers/new'),
      (AppAction.editProducts, 'add_product', Icons.add_box_outlined, '/products/new'),
      (AppAction.createExpenses, 'expense_add', Icons.receipt_outlined, '/expenses/new'),
      (AppAction.moveStock, 'add_transaction', Icons.swap_horiz, '/inventory/transactions/new'),
    ].where((a) => ref.watch(canProvider(a.$1)));

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.primaryLight],
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            name.isEmpty ? 'welcome_hi'.tr() : 'welcome_name'.tr(args: [name]),
            style: const TextStyle(
                color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
          ),
          Text('welcome_quick_overview'.tr(),
              style: const TextStyle(color: Colors.white70)),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (_, label, icon, route) in actions)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.1),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => context.push(route),
                    icon: Icon(icon, size: 18, color: AppColors.secondary),
                    label: Text(label.tr()),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Overview extends ConsumerWidget {
  final DashboardData data;
  const _Overview({required this.data});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final change = data.salesChange;
    final stats = [
      _Stat(
        label: 'dash_sales_month',
        value: formatMoney(data.salesMonth),
        icon: Icons.trending_up,
        note: change == null
            ? 'dash_invoices_count'.tr(args: ['${data.count('invoices_month')}'])
            : 'dash_vs_last_month'.tr(args: [
                '\u200E${change >= 0 ? '+' : '−'}${(change.abs() * 100).toStringAsFixed(0)}%'
              ]),
        noteColor: change == null
            ? null
            : (change >= 0 ? AppColors.success : AppColors.error),
        route: '/sales',
      ),
      _Stat(
        label: 'dash_collected_month',
        value: formatMoney(data.collectedMonth),
        icon: Icons.payments_outlined,
        route: '/payments',
      ),
      _Stat(
        label: 'dash_receivables',
        value: formatMoney(data.receivables),
        icon: Icons.account_balance_wallet_outlined,
        note: data.overdue > 0
            ? 'dash_overdue'.tr(args: [formatMoney(data.overdue)])
            : 'dash_open_invoices'.tr(args: ['${data.count('open_invoices')}']),
        noteColor: data.overdue > 0 ? AppColors.error : null,
        route: '/reports/receivables/ar-aging',
      ),
      if (data.showsFinance)
        _Stat(
          label: 'dash_profit_month',
          value: formatMoney(data.profitMonth),
          icon: Icons.savings_outlined,
          note: 'dash_profit_note'.tr(),
          route: '/accounting/reports/income-statement',
        ),
      _Stat(
        label: 'dash_low_stock',
        value: '${data.count('low_stock')}',
        icon: Icons.warning_amber_rounded,
        note: 'dash_of_products'.tr(args: ['${data.count('products')}']),
        noteColor: data.count('low_stock') > 0 ? AppColors.warning : null,
        route: '/reports/inventory/low-stock',
      ),
      _Stat(
        label: 'customers',
        value: '${data.count('customers')}',
        icon: Icons.groups_outlined,
        route: '/sales/customers',
      ),
      if (data.showsFinance)
        _Stat(
          label: 'active_employees',
          value: '${data.count('employees')}',
          icon: Icons.badge_outlined,
          route: '/employees',
        ),
    ];
    final months = ref.watch(dashboardMonthsProvider);
    final products = data.topProducts(context.locale.languageCode);

    final chart = SectionCard(
      title: (data.showsFinance ? 'dash_chart_finance' : 'dash_chart_sales').tr(),
      subtitle:
          (data.showsFinance ? 'dash_chart_finance_note' : 'dash_chart_sales_note')
              .tr(),
      trailing: SegmentedButton<int>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [
          for (final m in [6, 12])
            ButtonSegment(value: m, label: Text('dash_months_$m'.tr())),
        ],
        selected: {months},
        onSelectionChanged: (v) =>
            ref.read(dashboardMonthsProvider.notifier).state = v.first,
      ),
      child:
          MonthlyChart(months: data.months, showsFinance: data.showsFinance),
    );
    final topProducts = SectionCard(
      title: 'dash_top_products'.tr(),
      child: products.isEmpty
          ? Text('no_data'.tr())
          : RankedBars(
              items: products,
              onTap: (i) => context.push('/products/${i.id}')),
    );
    final topCustomers = SectionCard(
      title: 'dash_top_customers'.tr(),
      child: data.topCustomers.isEmpty
          ? Text('no_data'.tr())
          : RankedBars(
              items: data.topCustomers,
              onTap: (i) => context.push('/sales/customers/${i.id}')),
    );
    final recent = _RecentInvoices(invoices: data.recentInvoices);

    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 900;
      final columns = box.maxWidth >= 1000
          ? 4
          : box.maxWidth >= 640
              ? 3
              : 2;
      const gap = 12.0;
      final width = (box.maxWidth - gap * (columns - 1)) / columns;
      Widget pair(Widget a, Widget b, {int flexA = 1}) => wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: flexA, child: a),
                const SizedBox(width: 16),
                Expanded(child: b),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, b]);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final s in stats) SizedBox(width: width, child: s),
            ],
          ),
          const SizedBox(height: 16),
          pair(chart, recent, flexA: 2),
          pair(topProducts, topCustomers),
        ],
      );
    });
  }
}

class _Stat extends ConsumerWidget {
  final String label;
  final String value;
  final IconData icon;
  final String? note;
  final Color? noteColor;
  final String route;

  const _Stat({
    required this.label,
    required this.value,
    required this.icon,
    this.note,
    this.noteColor,
    required this.route,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final opens = canOpen(ref.watch(currentRoleProvider), route);
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: opens ? () => context.push(route) : null,
        child: SizedBox(
          height: 128,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 18, color: AppColors.secondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(label.tr(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: muted)),
                    ),
                  ],
                ),
                const Spacer(),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(value,
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (noteColor != null) ...[
                      Icon(Icons.circle, size: 8, color: noteColor),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(note ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: muted)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentInvoices extends StatelessWidget {
  final List<Map<String, dynamic>> invoices;
  const _RecentInvoices({required this.invoices});

  static const _colors = {
    'paid': AppColors.success,
    'partially_paid': AppColors.warning,
    'cancelled': AppColors.error,
  };

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'dash_recent_invoices'.tr(),
      trailing: TextButton(
        onPressed: () => context.go('/sales'),
        child: Text('show_all'.tr()),
      ),
      child: invoices.isEmpty
          ? Text('no_invoices'.tr())
          : Column(
              children: [
                for (final i in invoices)
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => context.push('/sales/${i['id']}'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    (i['customer_name'] ?? i['invoice_number'])
                                        as String,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                Text(i['invoice_date'] as String? ?? '',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(formatMoney((i['total'] as num?) ?? 0),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 4),
                              StatusChip(
                                label: 'status_${i['status']}'.tr(),
                                color: _colors[i['status']] ?? AppColors.info,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
