import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/crm_providers.dart';
import '../utils/crm_ui.dart';
import 'task_form_dialog.dart';
import 'task_tile.dart';

/// The open tasks of one customer or one deal, with a button to add another.
class RelatedTasks extends ConsumerWidget {
  final CrmScope scope;
  final String? customerId;
  final String? customerName;

  const RelatedTasks({
    super.key,
    required this.scope,
    this.customerId,
    this.customerName,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(crmRelatedTasksProvider(scope));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('nav_crm_tasks'.tr(),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            if (ref.watch(crmCanEditProvider))
              TextButton.icon(
                icon: const Icon(Icons.add_task, size: 18),
                label: Text('crm_new_task'.tr()),
                onPressed: () => showTaskForm(
                  context,
                  customerId: customerId,
                  customerName: customerName,
                  dealId: scope.dealId,
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        tasks.when(
          skipLoadingOnRefresh: true,
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => CrmErrorView(
              error: e, onRetry: () => ref.invalidate(crmRelatedTasksProvider)),
          data: (items) => items.isEmpty
              ? Text('crm_no_open_tasks'.tr(),
                  style: TextStyle(color: mutedText(context)))
              : Column(children: [
                  for (final t in items)
                    TaskTile(key: ValueKey(t.id), task: t, showLinks: false),
                ]),
        ),
      ],
    );
  }
}
