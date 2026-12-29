import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../models/crm_models.dart';
import '../providers/crm_providers.dart';
import '../utils/crm_ui.dart';
import '../widgets/deal_actions.dart';
import '../widgets/deal_form_dialog.dart';
import '../widgets/related_tasks.dart';
import '../widgets/timeline_view.dart';

class DealDetailsScreen extends ConsumerWidget {
  final String dealId;

  const DealDetailsScreen({super.key, required this.dealId});

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    if (!await confirmCrm(context, 'crm_delete_deal_confirm'.tr()) ||
        !context.mounted) {
      return;
    }
    final service = ref.read(crmServiceProvider);
    if (await tryCrm(context, () => service.deleteDeal(dealId)) &&
        context.mounted) {
      refreshCrm(ref);
      context.canPop() ? context.pop() : context.go('/crm/pipeline');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(crmDealProvider(dealId));
    final canEdit = ref.watch(crmCanEditProvider);
    final deal = async.valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text('crm_deal'.tr()),
        leading: context.canPop()
            ? null
            : BackButton(onPressed: () => context.go('/crm/pipeline')),
        actions: [
          if (deal != null && canEdit) ...[
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'edit'.tr(),
              onPressed: () => showDealForm(context, deal: deal),
            ),
            if (ref.watch(crmCanManageProvider))
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'delete'.tr(),
                onPressed: () => _delete(context, ref),
              ),
          ],
        ],
      ),
      body: async.when(
        skipLoadingOnRefresh: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => CrmErrorView(
            error: e, onRetry: () => ref.invalidate(crmDealProvider(dealId))),
        data: (deal) => deal == null
            ? Center(child: Text('crm_deal_not_found'.tr()))
            : _Body(deal: deal, canEdit: canEdit),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  final CrmDeal deal;
  final bool canEdit;

  const _Body({required this.deal, required this.canEdit});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = (customerId: null, dealId: deal.id);
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Summary(deal: deal, canEdit: canEdit),
        const SizedBox(height: 16),
        RelatedTasks(
          scope: scope,
          customerId: deal.customerId,
          customerName: deal.customerName,
        ),
      ],
    );
    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('crm_history'.tr(),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        TimelineView(scope: (customerId: null, dealId: deal.id)),
      ],
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: LayoutBuilder(
            builder: (context, box) => box.maxWidth < 800
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [left, const SizedBox(height: 16), right])
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: left),
                      const SizedBox(width: 24),
                      Expanded(child: right),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _Summary extends ConsumerWidget {
  final CrmDeal deal;
  final bool canEdit;

  const _Summary({required this.deal, required this.canEdit});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stages = ref.watch(crmStagesProvider).valueOrNull ?? const [];
    final team = ref.watch(crmTeamProvider).valueOrNull ?? const [];
    final owner = team.where((m) => m.id == deal.ownerId).firstOrNull;
    final stage = stages.where((s) => s.id == deal.stageId).firstOrNull;
    final lang = context.locale.languageCode;
    final muted = mutedText(context);

    Widget row(IconData icon, String text,
            {VoidCallback? onTap, Color? color}) =>
        InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Icon(icon, size: 18, color: color ?? muted),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(text,
                      style: TextStyle(
                          color: onTap != null ? AppColors.info : color)),
                ),
              ],
            ),
          ),
        );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(deal.title,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(formatMoney(deal.value, deal.currency),
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.secondary)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in stages)
                  ChoiceChip(
                    label: Text(s.label(lang)),
                    selected: s.id == deal.stageId,
                    selectedColor: stageColor(s).withValues(alpha: 0.3),
                    checkmarkColor: Theme.of(context).colorScheme.onSurface,
                    labelStyle: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface),
                    onSelected:
                        canEdit ? (_) => moveDeal(context, ref, deal, s) : null,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (deal.customerId != null)
              row(Icons.person_outline, deal.customerName ?? '-',
                  onTap: () =>
                      context.push('/sales/customers/${deal.customerId}')),
            if (owner != null)
              row(Icons.badge_outlined, '${'crm_owner'.tr()}: ${owner.name}'),
            if (deal.expectedCloseDate != null)
              row(
                Icons.event_outlined,
                '${'crm_expected_close'.tr()}: ${formatDay(deal.expectedCloseDate!)}',
                color: deal.isLate(DateTime.now()) ? AppColors.error : null,
              ),
            row(sourceIcon(deal.source),
                '${'crm_source'.tr()}: ${'crm_source_${deal.source}'.tr()}'),
            if (deal.lostReason != null)
              row(Icons.info_outline,
                  'crm_lost_because'.tr(args: [deal.lostReason!]),
                  color: AppColors.error),
            if (deal.notes != null) row(Icons.notes, deal.notes!),
            if (deal.invoiceId != null)
              row(Icons.receipt_long, 'crm_open_invoice'.tr(),
                  onTap: () => context.push('/sales/${deal.invoiceId}'))
            else if (canEdit &&
                deal.customerId != null &&
                stage != null &&
                !stage.isLost) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => context.push(Uri(
                  path: '/sales/new',
                  queryParameters: {
                    'customer': deal.customerId,
                    'deal': deal.id,
                  },
                ).toString()),
                icon: const Icon(Icons.receipt_long, size: 18),
                label: Text('crm_create_invoice'.tr()),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
