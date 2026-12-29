import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../widgets/shared/app_bar_actions.dart';
import '../../../widgets/shared/app_shell.dart';
import '../../crm/utils/crm_ui.dart';
import '../models/hunter_models.dart';
import '../providers/hunter_providers.dart';
import '../widgets/hunter_form.dart';
import '../widgets/hunter_job_view.dart';

class AiBusinessHunterScreen extends ConsumerStatefulWidget {
  const AiBusinessHunterScreen({super.key});

  @override
  ConsumerState<AiBusinessHunterScreen> createState() =>
      _AiBusinessHunterScreenState();
}

class _AiBusinessHunterScreenState
    extends ConsumerState<AiBusinessHunterScreen> {
  String? _openId;
  HunterJob? _template;

  void _close({HunterJob? similarTo}) => setState(() {
        _openId = null;
        _template = similarTo;
      });

  @override
  Widget build(BuildContext context) {
    final jobs = ref.watch(hunterJobsProvider);
    return PopScope(
      canPop: _openId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: AppShell(
        currentRoute: '/ai-business-hunter',
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: Text('ai_business_hunter'.tr()),
            automaticallyImplyLeading: false,
            leading: _openId == null
                ? pageLeading(context)
                : BackButton(onPressed: _close),
            actions: const [AppBarActions()],
          ),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: jobs.when(
                  skipLoadingOnRefresh: true,
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => CrmErrorView(
                      error: e,
                      onRetry: () => ref.invalidate(hunterJobsProvider)),
                  data: _body,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(List<HunterJob> jobs) {
    if (_openId != null) {
      final job = jobs.where((j) => j.id == _openId).firstOrNull;
      // A search that has just started arrives a moment later.
      if (job == null) return const Center(child: CircularProgressIndicator());
      return HunterJobView(job: job, onSimilar: () => _close(similarTo: job));
    }
    final usage = ref.watch(hunterUsageProvider).valueOrNull;
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 16),
      children: [
        HunterForm(
          key: ValueKey(_template?.id),
          template: _template,
          onStarted: (id) {
            ref.invalidate(hunterUsageProvider);
            setState(() {
              _openId = id;
              _template = null;
            });
          },
        ),
        if (jobs.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('hunter_history'.tr(),
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          if (usage != null && usage.isNotEmpty)
            Text(
                'hunter_usage'
                    .tr(args: ['${usage['jobs']}', '${usage['searches']}']),
                style: TextStyle(fontSize: 12, color: mutedText(context))),
          const SizedBox(height: 8),
          for (final job in jobs)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                onTap: () => setState(() => _openId = job.id),
                title: Text(
                    '${job.products.join('، ')} – ${job.targetCountries.join('، ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                subtitle: Text(
                    '${formatDayTime(job.createdAt.toLocal())}  •  ${job.leadsCount > 0 ? 'hunter_companies_count'.tr(args: [
                            '${job.leadsCount}'
                          ]) : job.stageKey.tr()}'),
                trailing: job.isActive
                    ? SizedBox.square(
                        dimension: 22,
                        child: CircularProgressIndicator(
                            strokeWidth: 3, value: job.progress / 100))
                    : Icon(
                        job.hasFailed
                            ? Icons.error_outline
                            : Icons.check_circle_outline,
                        color: hunterJobColor(job)),
              ),
            ),
        ],
      ],
    );
  }
}
