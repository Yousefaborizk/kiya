import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/shared/page_parts.dart';
import '../../../widgets/shared/paged_list_view.dart';
import '../models/audit_entry.dart';
import '../providers/admin_providers.dart';

const _tables = [
  'customers',
  'products',
  'product_categories',
  'warehouses',
  'invoices',
  'payments',
  'expenses',
  'accounts',
  'journal_entries',
  'employees',
  'employee_salaries',
  'employee_documents',
  'job_titles',
  'departments',
  'branches',
  'users',
  'roles',
  'settings',
];

const _actions = {
  'insert': (Icons.add_circle_outline, AppColors.success),
  'update': (Icons.edit_outlined, AppColors.info),
  'delete': (Icons.delete_outline, AppColors.error),
};

/// Every recorded change: who, when, and the value before and after.
class AuditLogScreen extends ConsumerWidget {
  const AuditLogScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(auditFilterProvider);
    void setFilter(AuditFilter f) =>
        ref.read(auditFilterProvider.notifier).state = f;

    return AppPage(
      route: '/audit-logs',
      title: 'nav_audit_logs'.tr(),
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'refresh'.tr(),
          onPressed: () => ref.invalidate(auditLogProvider),
        ),
      ],
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 220,
                  child: DropdownButtonFormField<String?>(
                    initialValue: filter.table,
                    isExpanded: true,
                    decoration:
                        InputDecoration(labelText: 'audit_section'.tr()),
                    items: [
                      DropdownMenuItem(value: null, child: Text('all'.tr())),
                      for (final t in _tables)
                        DropdownMenuItem(
                            value: t, child: Text('audit_t_$t'.tr())),
                    ],
                    onChanged: (t) =>
                        setFilter(AuditFilter(table: t, action: filter.action)),
                  ),
                ),
                for (final a in _actions.keys)
                  FilterChip(
                    label: Text('audit_$a'.tr()),
                    selected: filter.action == a,
                    onSelected: (on) => setFilter(AuditFilter(
                        table: filter.table, action: on ? a : null)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: AsyncBody(
                value: ref.watch(auditLogProvider),
                onRetry: () => ref.invalidate(auditLogProvider),
                builder: (entries) => entries.isEmpty
                    ? EmptyStateWidget(
                        icon: Icons.history,
                        title: 'no_data'.tr(),
                        subtitle: 'audit_empty_hint'.tr(),
                      )
                    : PagedListView(
                        itemCount: entries.length,
                        hasMore: ref.read(auditLogProvider.notifier).hasMore,
                        onLoadMore:
                            ref.read(auditLogProvider.notifier).loadMore,
                        padding: const EdgeInsets.only(bottom: 16),
                        itemBuilder: (_, i) => _EntryCard(
                            key: ValueKey(entries[i].id), entry: entries[i]),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryCard extends StatelessWidget {
  final AuditEntry entry;
  const _EntryCard({super.key, required this.entry});

  String _value(Object? v) {
    if (v == null || v == '') return '—';
    if (v is bool) return (v ? 'yes' : 'no').tr();
    return '$v';
  }

  @override
  Widget build(BuildContext context) {
    final (icon, color) =
        _actions[entry.action] ?? (Icons.circle_outlined, AppColors.info);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final name = entry.recordName;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        leading: Icon(icon, color: color),
        title: Text(
          [
            'audit_${entry.action}'.tr(),
            'audit_t_${entry.table}'.tr(),
            if (name != null) name,
          ].join('  •  '),
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '${entry.userName ?? 'audit_system'.tr()}  •  ${formatDateTime(entry.createdAt)}',
          style: TextStyle(fontSize: 12, color: muted),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          for (final f in entry.fields)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 130,
                    child: Text(
                      trExists('audit_f_$f')
                          ? 'audit_f_$f'.tr()
                          : f.replaceAll('_', ' '),
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      entry.action == 'update'
                          ? 'audit_change'.tr(args: [
                              _value(entry.before[f]),
                              _value(entry.after[f]),
                            ])
                          : _value(entry.after[f] ?? entry.before[f]),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
