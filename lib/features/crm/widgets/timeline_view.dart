import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../models/crm_models.dart';
import '../providers/crm_providers.dart';
import '../utils/crm_ui.dart';

/// Write a note or log a call, then read everything that happened before.
class TimelineView extends ConsumerWidget {
  final CrmScope scope;

  const TimelineView({super.key, required this.scope});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timeline = ref.watch(crmTimelineProvider(scope));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ref.watch(crmCanEditProvider)) _Composer(scope: scope),
        timeline.when(
          skipLoadingOnRefresh: true,
          loading: () => const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => CrmErrorView(
              error: e, onRetry: () => ref.invalidate(crmTimelineProvider)),
          data: (state) => state.entries.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('crm_no_history'.tr(),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: mutedText(context))),
                )
              : Column(
                  children: [
                    for (final entry in state.entries)
                      _TimelineTile(entry: entry, inDeal: scope.dealId != null),
                    if (state.hasMore)
                      TextButton(
                        onPressed: () => tryCrm(
                            context,
                            ref
                                .read(crmTimelineProvider(scope).notifier)
                                .loadMore),
                        child: Text('crm_show_older'.tr()),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _Composer extends ConsumerStatefulWidget {
  final CrmScope scope;
  const _Composer({required this.scope});

  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer> {
  final _text = TextEditingController();
  String _kind = 'note';
  bool _saving = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final body = _text.text.trim();
    if (body.isEmpty || _saving) return;
    setState(() => _saving = true);
    final ok = await tryCrm(
      context,
      () => ref.read(crmServiceProvider).addEvent(
            customerId: widget.scope.customerId,
            dealId: widget.scope.dealId,
            kind: _kind,
            body: body,
          ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    _text.clear();
    ref.invalidate(crmTimelineProvider);
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _text,
                minLines: 1,
                maxLines: 5,
                decoration: InputDecoration(hintText: 'crm_note_hint'.tr()),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final kind in TimelineEntry.manualKinds)
                          ChoiceChip(
                            avatar: Icon(_icon(kind), size: 15),
                            showCheckmark: false,
                            label: Text('crm_event_$kind'.tr()),
                            selected: _kind == kind,
                            onSelected: (_) => setState(() => _kind = kind),
                          ),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    onPressed: _saving ? null : _save,
                    child: Text('add'.tr()),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

IconData _icon(String kind) => switch (kind) {
      'note' => Icons.sticky_note_2_outlined,
      'call' => Icons.call_outlined,
      'meeting' => Icons.groups_outlined,
      'email' => Icons.mail_outline,
      'deal_created' => Icons.handshake_outlined,
      'deal_stage' => Icons.trending_up,
      'task_done' => Icons.check_circle_outline,
      'converted' => Icons.person_add_alt,
      'invoice' => Icons.receipt_long,
      'payment' => Icons.payments_outlined,
      'whatsapp' => Icons.chat,
      'facebook' => Icons.facebook,
      _ => Icons.person_outline,
    };

Color _color(String kind) => switch (kind) {
      'payment' || 'task_done' || 'whatsapp' => AppColors.success,
      'invoice' || 'deal_stage' || 'deal_created' => AppColors.secondary,
      'converted' || 'facebook' || 'customer_created' => AppColors.info,
      _ => AppColors.textSecondaryDark,
    };

class _TimelineTile extends ConsumerWidget {
  final TimelineEntry entry;
  final bool inDeal;

  const _TimelineTile({required this.entry, required this.inDeal});

  String _title(BuildContext context, List<CrmStage> stages) {
    final meta = entry.meta;
    double amount(String key) => (meta[key] as num? ?? 0).toDouble();
    String stage(String key) =>
        stages
            .where((s) => s.id == meta[key])
            .firstOrNull
            ?.label(context.locale.languageCode) ??
        '-';
    return switch (entry.kind) {
      'deal_created' => 'crm_event_deal_created'.tr(args: [
          entry.body ?? '',
          formatMoney(amount('value'), '${meta['currency'] ?? ''}')
        ]),
      'deal_stage' => 'crm_event_deal_stage'
          .tr(args: [entry.body ?? '', stage('from'), stage('to')]),
      'task_done' => 'crm_event_task_done'.tr(args: [entry.body ?? '']),
      'converted' =>
        'crm_event_converted'.tr(args: ['crm_source_${meta['source']}'.tr()]),
      'invoice' => 'crm_event_invoice'
          .tr(args: [entry.body ?? '', formatMoney(amount('total'), 'EGP')]),
      'payment' => 'crm_event_payment'
          .tr(args: [formatMoney(amount('amount'), 'EGP'), entry.body ?? '']),
      'whatsapp' ||
      'facebook' =>
        'crm_event_${entry.kind}'.tr(args: ['${meta['count'] ?? 1}']),
      'customer_created' => 'crm_event_customer_created'.tr(),
      _ => entry.body ?? '',
    };
  }

  /// The second line, only where the title does not already say it.
  String? _detail() => switch (entry.kind) {
        'whatsapp' || 'facebook' => entry.body,
        'deal_stage' => entry.meta['reason'] == null
            ? null
            : 'crm_lost_because'.tr(args: ['${entry.meta['reason']}']),
        'invoice' when entry.meta['status'] == 'cancelled' =>
          'crm_invoice_cancelled'.tr(),
        _ => null,
      };

  String? get _route => switch (entry.refType) {
        'invoice' => '/sales/${entry.refId}',
        'crm_deal' when !inDeal => '/crm/deals/${entry.refId}',
        'whatsapp_conversation' => '/whatsapp-inbox',
        'facebook_conversation' => '/facebook-inbox',
        _ => null,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stages = ref.watch(crmStagesProvider).valueOrNull ?? const [];
    final team = ref.watch(crmTeamProvider).valueOrNull ?? const [];
    final actor = team.where((m) => m.id == entry.actor).firstOrNull?.name;
    final mine = entry.actor == ref.watch(crmServiceProvider).userId;
    final canEdit = ref.watch(crmCanEditProvider);
    final color = _color(entry.kind);
    final muted = mutedText(context);
    final detail = _detail();
    final route = _route;

    return InkWell(
      onTap: route == null ? null : () => context.push(route),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: color.withValues(alpha: 0.15),
              child: Icon(_icon(entry.kind), size: 17, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_title(context, stages),
                      style: TextStyle(
                          fontWeight: entry.isManual ? null : FontWeight.w600)),
                  if (detail != null)
                    Text(detail,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: muted)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (entry.isManual) 'crm_event_${entry.kind}'.tr(),
                      if (actor != null) actor,
                      formatDayTime(entry.at),
                    ].join('  •  '),
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                ],
              ),
            ),
            if (entry.isManual && mine && canEdit)
              IconButton(
                tooltip: 'delete'.tr(),
                icon: Icon(Icons.close, size: 16, color: muted),
                onPressed: () async {
                  if (!await confirmCrm(
                          context, 'crm_delete_note_confirm'.tr()) ||
                      !context.mounted) {
                    return;
                  }
                  final service = ref.read(crmServiceProvider);
                  if (await tryCrm(
                          context, () => service.deleteEvent(entry.eventId!)) &&
                      context.mounted) {
                    ref.invalidate(crmTimelineProvider);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }
}
