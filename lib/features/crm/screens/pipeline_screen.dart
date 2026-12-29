import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../widgets/shared/app_bar_actions.dart';
import '../../../widgets/shared/app_shell.dart';
import '../models/crm_models.dart';
import '../providers/crm_providers.dart';
import '../utils/crm_ui.dart';
import '../widgets/deal_actions.dart';
import '../widgets/deal_form_dialog.dart';

class PipelineScreen extends ConsumerStatefulWidget {
  const PipelineScreen({super.key});

  @override
  ConsumerState<PipelineScreen> createState() => _PipelineScreenState();
}

class _PipelineScreenState extends ConsumerState<PipelineScreen> {
  final _scroll = ScrollController();
  String _search = '';
  bool _mineOnly = false;

  /// Deals already shown in their new column while the server is saving.
  final Map<String, CrmDeal> _moving = {};

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _move(CrmDeal deal, CrmStage stage) async {
    if (deal.stageId == stage.id) return;
    if (!stage.isLost) {
      setState(() => _moving[deal.id] = deal.movedTo(stage));
    }
    await moveDeal(context, ref, deal, stage);
    if (!mounted) return;
    try {
      await ref.read(crmBoardProvider.future);
    } catch (_) {
      // The board shows its own error.
    }
    if (mounted) setState(() => _moving.remove(deal.id));
  }

  List<CrmDeal> _visible(List<CrmDeal> deals) {
    final me = ref.read(crmServiceProvider).userId;
    final q = _search.trim().toLowerCase();
    return [
      for (final d in deals)
        if ((!_mineOnly || d.ownerId == me) &&
            (q.isEmpty ||
                d.title.toLowerCase().contains(q) ||
                (d.customerName ?? '').toLowerCase().contains(q)))
          _moving[d.id] ?? d,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final stages = ref.watch(crmStagesProvider);
    final board = ref.watch(crmBoardProvider);
    final canEdit = ref.watch(crmCanEditProvider);

    return AppShell(
      currentRoute: '/crm/pipeline',
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text('nav_crm_pipeline'.tr()),
          automaticallyImplyLeading: false,
          leading: MediaQuery.of(context).size.width < 900
              ? IconButton(
                  icon: const Icon(Icons.menu),
                  onPressed: () => openAppDrawer(context),
                )
              : null,
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'refresh'.tr(),
              onPressed: () => refreshCrm(ref),
            ),
            const AppBarActions(),
          ],
        ),
        floatingActionButton: canEdit
            ? FloatingActionButton.extended(
                onPressed: () => showDealForm(context),
                icon: const Icon(Icons.add),
                label: Text('crm_new_deal'.tr()),
              )
            : null,
        body: switch ((stages, board)) {
          (AsyncValue(value: final s?), AsyncValue(value: final d?)) =>
            _board(context, s, _visible(d), canEdit),
          (AsyncError(:final error), _) ||
          (_, AsyncError(:final error)) =>
            CrmErrorView(
              error: error,
              onRetry: () {
                ref.invalidate(crmStagesProvider);
                ref.invalidate(crmBoardProvider);
              },
            ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }

  Widget _board(BuildContext context, List<CrmStage> stages,
      List<CrmDeal> deals, bool canEdit) {
    final probability = {for (final s in stages) s.id: s.probability / 100};
    final open = deals.where((d) => d.isOpen).toList();
    final now = DateTime.now();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 260,
                child: TextField(
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'crm_search_deals'.tr(),
                    prefixIcon: const Icon(Icons.search, size: 20),
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),
              ),
              FilterChip(
                label: Text('crm_my_deals'.tr()),
                selected: _mineOnly,
                onSelected: (v) => setState(() => _mineOnly = v),
              ),
              _Figure('crm_open_deals'.tr(), '${open.length}'),
              _Figure('crm_pipeline_value'.tr(),
                  formatTotals(totalsByCurrency(open))),
              Tooltip(
                message: 'crm_forecast_help'.tr(),
                child: _Figure(
                    'crm_forecast'.tr(),
                    formatTotals(totalsByCurrency(open,
                        weight: (d) => probability[d.stageId] ?? 0))),
              ),
              if (open.any((d) => d.isLate(now)))
                _Figure('crm_late_deals'.tr(),
                    '${open.where((d) => d.isLate(now)).length}',
                    color: AppColors.error),
            ],
          ),
        ),
        Expanded(
          child: Scrollbar(
            controller: _scroll,
            thumbVisibility: true,
            child: ListView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
              children: [
                for (final stage in stages)
                  _StageColumn(
                    stage: stage,
                    stages: stages,
                    deals: deals.where((d) => d.stageId == stage.id).toList(),
                    canEdit: canEdit,
                    onMove: _move,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const _Figure(this.label, this.value, {this.color});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label,
              style: TextStyle(fontSize: 11, color: mutedText(context))),
          Text(value,
              textDirection: ui.TextDirection.ltr,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.bold, color: color)),
        ],
      );
}

class _StageColumn extends StatelessWidget {
  final CrmStage stage;
  final List<CrmStage> stages;
  final List<CrmDeal> deals;
  final bool canEdit;
  final Future<void> Function(CrmDeal, CrmStage) onMove;

  const _StageColumn({
    required this.stage,
    required this.stages,
    required this.deals,
    required this.canEdit,
    required this.onMove,
  });

  @override
  Widget build(BuildContext context) {
    final color = stageColor(stage);
    final scheme = Theme.of(context).colorScheme;

    return DragTarget<CrmDeal>(
      onWillAcceptWithDetails: (d) => d.data.stageId != stage.id,
      onAcceptWithDetails: (d) => onMove(d.data, stage),
      builder: (context, incoming, _) => Container(
        width: 280,
        margin: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: incoming.isNotEmpty
              ? color.withValues(alpha: 0.16)
              : scheme.onSurface.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: incoming.isNotEmpty ? color : Colors.transparent),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 4,
              decoration: BoxDecoration(
                color: color,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(12)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${stage.label(context.locale.languageCode)} (${deals.length})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          formatTotals(totalsByCurrency(deals)),
                          textDirection: ui.TextDirection.ltr,
                          style: TextStyle(
                              fontSize: 12, color: mutedText(context)),
                        ),
                      ],
                    ),
                  ),
                  if (canEdit && stage.isOpen)
                    IconButton(
                      icon: const Icon(Icons.add, size: 20),
                      tooltip: 'crm_new_deal'.tr(),
                      onPressed: () => showDealForm(context, stageId: stage.id),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 72),
                itemCount: deals.length,
                itemBuilder: (context, i) => _draggable(context, deals[i]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _draggable(BuildContext context, CrmDeal deal) {
    final card = _DealCard(
      deal: deal,
      stages: stages,
      onMove: canEdit ? (stage) => onMove(deal, stage) : null,
    );
    if (!canEdit) return card;
    final feedback = Material(
      color: Colors.transparent,
      child: SizedBox(width: 264, child: Opacity(opacity: 0.9, child: card)),
    );
    final ghost = Opacity(opacity: 0.35, child: card);
    // On touch screens a plain drag would fight with scrolling.
    return switch (Theme.of(context).platform) {
      TargetPlatform.android ||
      TargetPlatform.iOS =>
        LongPressDraggable<CrmDeal>(
            data: deal,
            feedback: feedback,
            childWhenDragging: ghost,
            child: card),
      _ => Draggable<CrmDeal>(
          data: deal,
          feedback: feedback,
          childWhenDragging: ghost,
          child: card),
    };
  }
}

class _DealCard extends ConsumerWidget {
  final CrmDeal deal;
  final List<CrmStage> stages;
  final ValueChanged<CrmStage>? onMove;

  const _DealCard({required this.deal, required this.stages, this.onMove});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final team = ref.watch(crmTeamProvider).valueOrNull ?? const [];
    final owner = team.where((m) => m.id == deal.ownerId).firstOrNull;
    final now = DateTime.now();
    final late = deal.isLate(now);
    final days = now.difference(deal.stageChangedAt).inDays;
    final muted = mutedText(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.push('/crm/deals/${deal.id}'),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(deal.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  if (onMove != null)
                    PopupMenuButton<CrmStage>(
                      tooltip: 'crm_move_to'.tr(),
                      icon: Icon(Icons.more_vert, size: 18, color: muted),
                      onSelected: onMove,
                      itemBuilder: (_) => [
                        for (final s in stages)
                          if (s.id != deal.stageId)
                            PopupMenuItem(
                              value: s,
                              child: Row(
                                children: [
                                  Icon(Icons.circle,
                                      size: 10, color: stageColor(s)),
                                  const SizedBox(width: 10),
                                  Text(s.label(context.locale.languageCode)),
                                ],
                              ),
                            ),
                      ],
                    )
                  else
                    const SizedBox(height: 32),
                ],
              ),
              if (deal.customerName != null)
                Text(deal.customerName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: muted)),
              const SizedBox(height: 8),
              Text(formatMoney(deal.value, deal.currency),
                  textDirection: ui.TextDirection.ltr,
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (deal.isOpen && deal.expectedCloseDate != null)
                    CrmBadge(
                      icon: Icons.event_outlined,
                      text: formatDay(deal.expectedCloseDate!),
                      color: late ? AppColors.error : AppColors.info,
                    ),
                  if (deal.isOpen && days >= 7)
                    CrmBadge(
                      icon: Icons.hourglass_bottom,
                      text: 'crm_days_in_stage'.tr(args: ['$days']),
                      color: days >= 14 ? AppColors.warning : muted,
                    ),
                  if (deal.lostReason != null)
                    CrmBadge(text: deal.lostReason!, color: AppColors.error),
                  if (deal.invoiceId != null)
                    CrmBadge(
                        icon: Icons.receipt_long,
                        text: 'crm_invoiced'.tr(),
                        color: AppColors.success),
                  if (owner != null)
                    CrmBadge(
                        icon: Icons.person_outline,
                        text: owner.name,
                        color: muted),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
