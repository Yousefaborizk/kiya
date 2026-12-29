import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../models/crm_models.dart';
import '../providers/crm_providers.dart';
import '../utils/crm_ui.dart';
import 'task_form_dialog.dart';

class TaskTile extends ConsumerWidget {
  final CrmTask task;

  /// Off inside a customer's or a deal's own page, where it is obvious.
  final bool showLinks;

  const TaskTile({super.key, required this.task, this.showLinks = true});

  Future<void> _setStatus(
      BuildContext context, WidgetRef ref, String status) async {
    // The tile is gone from the list by the time the message shows.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final service = ref.read(crmServiceProvider);
    if (!await tryCrm(context, () => service.setTaskStatus(task.id, status))) {
      return;
    }
    if (context.mounted) refreshCrm(ref);
    if (status != 'done') return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('crm_task_completed'.tr()),
        backgroundColor: AppColors.success,
        persist: false,
        action: task.customerId == null
            ? null
            : SnackBarAction(
                label: 'crm_schedule_next'.tr(),
                textColor: Colors.white,
                onPressed: () {
                  if (!navigator.mounted) return;
                  showTaskForm(
                    navigator.context,
                    customerId: task.customerId,
                    customerName: task.customerName,
                    dealId: task.dealId,
                  );
                },
              ),
      ));
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, String action) async {
    final service = ref.read(crmServiceProvider);
    switch (action) {
      case 'edit':
        await showTaskForm(context, task: task);
      case 'tomorrow':
      case 'next_week':
        final now = DateTime.now();
        final due = DateTime(
            now.year,
            now.month,
            now.day + (action == 'tomorrow' ? 1 : 7),
            task.dueAt.hour,
            task.dueAt.minute);
        if (await tryCrm(context, () => service.postponeTask(task, due)) &&
            context.mounted) {
          refreshCrm(ref);
        }
      case 'delete':
        if (!await confirmCrm(context, 'crm_delete_task_confirm'.tr()) ||
            !context.mounted) {
          return;
        }
        if (await tryCrm(context, () => service.deleteTask(task.id)) &&
            context.mounted) {
          refreshCrm(ref);
        }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = ref.watch(crmCanEditProvider);
    final canDelete = ref.watch(crmCanManageProvider) ||
        task.createdBy == ref.watch(crmServiceProvider).userId;
    final team = ref.watch(crmTeamProvider).valueOrNull ?? const [];
    final assignee = team.where((m) => m.id == task.assignedTo).firstOrNull;
    final late = task.isOpen && task.dueAt.isBefore(DateTime.now());
    final muted = mutedText(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding: const EdgeInsetsDirectional.only(start: 8, end: 4),
        onTap: canEdit && task.isOpen
            ? () => showTaskForm(context, task: task)
            : null,
        leading: Checkbox(
          value: task.status == 'done',
          shape: const CircleBorder(),
          onChanged: canEdit
              ? (v) => _setStatus(context, ref, v == true ? 'done' : 'open')
              : null,
        ),
        title: Row(
          children: [
            Icon(taskIcon(task.type), size: 16, color: muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                task.title,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  decoration: task.isOpen ? null : TextDecoration.lineThrough,
                ),
              ),
            ),
            if (task.priority == 'high')
              const Icon(Icons.flag, size: 16, color: AppColors.error),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                formatDayTime(task.completedAt ?? task.dueAt),
                style: TextStyle(
                  fontSize: 12,
                  color: late ? AppColors.error : muted,
                  fontWeight: late ? FontWeight.bold : null,
                ),
              ),
              if (assignee != null)
                Text(assignee.name,
                    style: TextStyle(fontSize: 12, color: muted)),
              if (showLinks && task.customerName != null)
                InkWell(
                  onTap: () =>
                      context.push('/sales/customers/${task.customerId}'),
                  child: Text(task.customerName!,
                      style:
                          const TextStyle(fontSize: 12, color: AppColors.info)),
                ),
              if (showLinks && task.dealTitle != null)
                InkWell(
                  onTap: () => context.push('/crm/deals/${task.dealId}'),
                  child: Text(task.dealTitle!,
                      style:
                          const TextStyle(fontSize: 12, color: AppColors.info)),
                ),
              if (task.notes != null)
                Text(task.notes!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: muted)),
            ],
          ),
        ),
        trailing: canEdit && task.isOpen
            ? PopupMenuButton<String>(
                onSelected: (v) => _menu(context, ref, v),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'edit', child: Text('edit'.tr())),
                  PopupMenuItem(
                      value: 'tomorrow', child: Text('crm_to_tomorrow'.tr())),
                  PopupMenuItem(
                      value: 'next_week', child: Text('crm_to_next_week'.tr())),
                  if (canDelete)
                    PopupMenuItem(value: 'delete', child: Text('delete'.tr())),
                ],
              )
            : null,
      ),
    );
  }
}
