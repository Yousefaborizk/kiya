import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../models/crm_models.dart';
import '../providers/crm_providers.dart';
import '../utils/crm_ui.dart';
import 'deal_form_dialog.dart';
import 'related_tasks.dart';
import 'timeline_view.dart';

/// The working side of a customer's page: balance, deals, tasks and history.
class CustomerCrmTab extends ConsumerWidget {
  final String customerId;
  final String customerName;

  const CustomerCrmTab({
    super.key,
    required this.customerId,
    required this.customerName,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = (customerId: customerId, dealId: null);
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Deals(customerId: customerId, customerName: customerName),
        const SizedBox(height: 20),
        RelatedTasks(
          scope: scope,
          customerId: customerId,
          customerName: customerName,
        ),
      ],
    );
    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('crm_history'.tr(),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        TimelineView(scope: scope),
      ],
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Figures(customerId: customerId),
              const SizedBox(height: 20),
              LayoutBuilder(
                builder: (context, box) => box.maxWidth < 800
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [left, const SizedBox(height: 20), right])
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: left),
                          const SizedBox(width: 24),
                          Expanded(child: right),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Figures extends ConsumerWidget {
  final String customerId;
  const _Figures({required this.customerId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(crmCustomerSummaryProvider(customerId)).valueOrNull;
    String money(double? v) => v == null ? '…' : formatMoney(v, 'EGP');

    Widget tile(String label, String value, [Color? color]) => Container(
          constraints: const BoxConstraints(minWidth: 150),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).cardTheme.color,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Theme.of(context).dividerColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(fontSize: 12, color: mutedText(context))),
              const SizedBox(height: 4),
              Text(value,
                  style: TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold, color: color)),
            ],
          ),
        );

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        tile('crm_total_invoiced'.tr(), money(s?.invoiced)),
        tile('crm_total_paid'.tr(), money(s?.paid), AppColors.success),
        tile('crm_balance_due'.tr(), money(s?.balance),
            (s?.balance ?? 0) > 0 ? AppColors.error : null),
        tile('crm_open_deals'.tr(), '${s?.openDeals ?? '…'}'),
        tile('crm_tasks_open'.tr(), '${s?.openTasks ?? '…'}'),
      ],
    );
  }
}

class _Deals extends ConsumerWidget {
  final String customerId;
  final String customerName;

  const _Deals({required this.customerId, required this.customerName});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stages = ref.watch(crmStagesProvider).valueOrNull ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('crm_deals'.tr(),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            if (ref.watch(crmCanEditProvider))
              TextButton.icon(
                icon: const Icon(Icons.add, size: 18),
                label: Text('crm_new_deal'.tr()),
                onPressed: () => showDealForm(context,
                    customerId: customerId, customerName: customerName),
              ),
          ],
        ),
        const SizedBox(height: 4),
        ref.watch(crmCustomerDealsProvider(customerId)).when(
              skipLoadingOnRefresh: true,
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => CrmErrorView(
                  error: e,
                  onRetry: () => ref.invalidate(crmCustomerDealsProvider)),
              data: (deals) => deals.isEmpty
                  ? Text('crm_no_deals'.tr(),
                      style: TextStyle(color: mutedText(context)))
                  : Column(
                      children: [
                        for (final d in deals) _tile(context, d, stages),
                      ],
                    ),
            ),
      ],
    );
  }

  Widget _tile(BuildContext context, CrmDeal deal, List<CrmStage> stages) {
    final stage = stages.where((s) => s.id == deal.stageId).firstOrNull;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: () => context.push('/crm/deals/${deal.id}'),
        title: Text(deal.title,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(formatMoney(deal.value, deal.currency)),
        trailing: stage == null
            ? null
            : CrmBadge(
                text: stage.label(context.locale.languageCode),
                color: stageColor(stage)),
      ),
    );
  }
}
