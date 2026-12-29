import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/shared/app_bar_actions.dart';
import '../../../widgets/shared/app_shell.dart';
import '../models/crm_models.dart';
import '../providers/crm_providers.dart';
import '../utils/crm_ui.dart';
import '../widgets/task_form_dialog.dart';
import '../widgets/task_tile.dart';

class TasksScreen extends ConsumerWidget {
  const TasksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = ref.watch(crmMyTasksOnlyProvider);

    return AppShell(
      currentRoute: '/crm/tasks',
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: Text('nav_crm_tasks'.tr()),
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
            bottom: TabBar(tabs: [
              Tab(text: 'crm_tasks_open'.tr()),
              Tab(text: 'crm_tasks_done'.tr()),
            ]),
          ),
          floatingActionButton: ref.watch(crmCanEditProvider)
              ? FloatingActionButton.extended(
                  onPressed: () => showTaskForm(context),
                  icon: const Icon(Icons.add_task),
                  label: Text('crm_new_task'.tr()),
                )
              : null,
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                        value: true, label: Text('crm_my_tasks'.tr())),
                    ButtonSegment(
                        value: false, label: Text('crm_team_tasks'.tr())),
                  ],
                  selected: {mine},
                  onSelectionChanged: (s) =>
                      ref.read(crmMyTasksOnlyProvider.notifier).state = s.first,
                ),
              ),
              const Expanded(
                child: TabBarView(children: [_OpenTasks(), _DoneTasks()]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OpenTasks extends ConsumerWidget {
  const _OpenTasks();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(crmOpenTasksProvider).when(
            skipLoadingOnRefresh: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => CrmErrorView(
                error: e, onRetry: () => ref.invalidate(crmOpenTasksProvider)),
            data: (tasks) {
              if (tasks.isEmpty) {
                return SingleChildScrollView(
                  child: EmptyStateWidget(
                    icon: Icons.task_alt,
                    title: 'crm_no_open_tasks'.tr(),
                    subtitle: 'crm_no_open_tasks_hint'.tr(),
                  ),
                );
              }
              final now = DateTime.now();
              final groups = <TaskBucket, List<CrmTask>>{};
              for (final t in tasks) {
                (groups[t.bucket(now)] ??= []).add(t);
              }
              final rows = <Widget>[
                for (final bucket in TaskBucket.values)
                  if (groups[bucket] case final items?) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        '${'crm_bucket_${bucket.name}'.tr()} (${items.length})',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: bucket == TaskBucket.overdue
                              ? AppColors.error
                              : null,
                        ),
                      ),
                    ),
                    for (final t in items)
                      TaskTile(key: ValueKey(t.id), task: t),
                  ],
              ];
              return _List(rows);
            },
          );
}

class _DoneTasks extends ConsumerWidget {
  const _DoneTasks();

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(crmDoneTasksProvider).when(
            skipLoadingOnRefresh: true,
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => CrmErrorView(
                error: e, onRetry: () => ref.invalidate(crmDoneTasksProvider)),
            data: (tasks) => tasks.isEmpty
                ? Center(child: Text('crm_no_done_tasks'.tr()))
                : _List([
                    for (final t in tasks)
                      TaskTile(key: ValueKey(t.id), task: t),
                  ]),
          );
}

class _List extends StatelessWidget {
  final List<Widget> rows;
  const _List(this.rows);

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
            itemCount: rows.length,
            itemBuilder: (_, i) => rows[i],
          ),
        ),
      );
}
