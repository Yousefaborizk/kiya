import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../crm/utils/crm_ui.dart';
import '../models/hunter_models.dart';
import '../providers/hunter_providers.dart';
import 'hunter_lead_card.dart';

Color hunterJobColor(HunterJob job) => job.hasFailed
    ? AppColors.warning
    : job.isCompleted
        ? AppColors.success
        : AppColors.info;

/// The theme's chips lose their text on a dark background when selected.
TextStyle hunterChipText(BuildContext context) =>
    TextStyle(color: Theme.of(context).colorScheme.onSurface);

/// One search: how far it is, and the companies it found.
class HunterJobView extends ConsumerStatefulWidget {
  final HunterJob job;
  final VoidCallback onSimilar;

  const HunterJobView({super.key, required this.job, required this.onSimilar});

  @override
  ConsumerState<HunterJobView> createState() => _HunterJobViewState();
}

class _HunterJobViewState extends ConsumerState<HunterJobView> {
  LeadFilter _filter = LeadFilter.all;

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final leads = ref.watch(hunterLeadsProvider(job.id));
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
            child: HunterProgressCard(job: job, onSimilar: widget.onSimilar)),
        ...leads.when(
          skipLoadingOnRefresh: true,
          loading: () => const [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
          ],
          error: (e, _) => [
            SliverToBoxAdapter(
              child: CrmErrorView(
                  error: e,
                  onRetry: () => ref.invalidate(hunterLeadsProvider(job.id))),
            ),
          ],
          data: _leads,
        ),
      ],
    );
  }

  List<Widget> _leads(List<HunterLead> all) {
    if (all.isEmpty) return const [];
    // Companies that are not analysed yet come last, not among the weak ones.
    final shown = all.where(_filter.accepts).toList()
      ..sort((a, b) => a.isScored != b.isScored
          ? (a.isScored ? -1 : 1)
          : b.score.compareTo(a.score));
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in LeadFilter.values)
                ChoiceChip(
                  label: Text('${'hunter_filter_${f.name}'.tr()} '
                      '(${all.where(f.accepts).length})'),
                  labelStyle: hunterChipText(context),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                ),
            ],
          ),
        ),
      ),
      if (shown.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Center(child: Text('hunter_filter_empty'.tr())),
          ),
        ),
      SliverList.builder(
        itemCount: shown.length,
        itemBuilder: (_, i) =>
            HunterLeadCard(key: ValueKey(shown[i].id), lead: shown[i]),
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 24)),
    ];
  }
}

class HunterProgressCard extends ConsumerStatefulWidget {
  final HunterJob job;
  final VoidCallback onSimilar;

  const HunterProgressCard(
      {super.key, required this.job, required this.onSimilar});

  @override
  ConsumerState<HunterProgressCard> createState() => _HunterProgressCardState();
}

class _HunterProgressCardState extends ConsumerState<HunterProgressCard> {
  bool _busy = false;

  Future<void> _continue() async {
    setState(() => _busy = true);
    await tryHunter(
        context, () => ref.read(hunterRepoProvider).retryJob(widget.job.id));
    if (mounted) setState(() => _busy = false);
  }

  String? _note(HunterJob job) => switch (job.stateCode) {
        null => job.isActive ? 'hunter_runs_alone'.tr() : null,
        'ai_quota' when job.isActive => 'hunter_state_ai_quota'.tr(args: [
            '\u2066${DateFormat('hh:mm a', 'en').format((job.nextRunAt ?? DateTime.now()).toLocal())}\u2069'
          ]),
        _ when job.isActive => 'hunter_state_waiting'.tr(),
        'partial' ||
        'no_results' ||
        'only_known' ||
        'search_unavailable' ||
        'ai_failed' ||
        'stopped' =>
          'hunter_state_${job.stateCode}'.tr(),
        _ => job.hasFailed ? 'hunter_state_stopped'.tr() : null,
      };

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final color = hunterJobColor(job);
    final note = _note(job);
    final canContinue = job.hasFailed || job.stateCode == 'partial';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(job.products.join('، '),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            Text('${job.targetCountries.join('، ')}  •  ${job.industry}',
                style: TextStyle(color: mutedText(context))),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(
                    job.hasFailed
                        ? Icons.error_outline
                        : job.isCompleted
                            ? Icons.check_circle_outline
                            : job.isWaiting
                                ? Icons.schedule
                                : Icons.autorenew,
                    size: 18,
                    color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(job.stageKey.tr(),
                      style:
                          TextStyle(color: color, fontWeight: FontWeight.bold)),
                ),
                if (job.isActive)
                  Text('${job.progress}%', style: TextStyle(color: color)),
              ],
            ),
            if (job.isActive) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                    value: job.progress / 100,
                    minHeight: 6,
                    color: color,
                    backgroundColor: color.withValues(alpha: 0.2)),
              ),
            ],
            if (note != null) ...[
              const SizedBox(height: 8),
              Text(note, style: const TextStyle(fontSize: 13)),
            ],
            if (job.knownSkipped > 0)
              Text('hunter_known_skipped'.tr(args: ['${job.knownSkipped}']),
                  style: TextStyle(fontSize: 13, color: mutedText(context))),
            if (job.isTerminal) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (canContinue)
                    ElevatedButton.icon(
                      onPressed: _busy ? null : _continue,
                      icon: const Icon(Icons.play_arrow, size: 18),
                      label: Text('hunter_continue'.tr()),
                    ),
                  OutlinedButton.icon(
                    onPressed: widget.onSimilar,
                    icon: const Icon(Icons.copy_all, size: 18),
                    label: Text('hunter_search_similar'.tr()),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
