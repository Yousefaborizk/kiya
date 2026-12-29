import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/access/app_access.dart';
import '../../../core/theme/app_theme.dart';
import '../../../widgets/shared/page_parts.dart';
import '../data/admin_service.dart';
import '../providers/admin_providers.dart';

/// What each role may do, and how many people have it.
///
/// Read only: the rules live in the database policies, so a switch here would
/// promise something it cannot do.
class RolesScreen extends ConsumerWidget {
  const RolesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = ref.watch(usersListProvider).valueOrNull;

    return AppPage(
      route: '/roles',
      title: 'nav_roles'.tr(),
      body: PageColumn(
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline, color: AppColors.info),
              title: Text('roles_intro'.tr(),
                  style: const TextStyle(fontSize: 13)),
              trailing: TextButton(
                onPressed: () => context.go('/users'),
                child: Text('nav_users'.tr()),
              ),
            ),
          ),
          for (final role in AdminService.roleOrder)
            Card(
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                shape: const Border(),
                leading: const Icon(Icons.shield_outlined,
                    color: AppColors.secondary),
                title: Text('role_$role'.tr(),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('role_${role}_desc'.tr(),
                    style: const TextStyle(fontSize: 12)),
                trailing: users == null
                    ? null
                    : StatusChip(
                        icon: Icons.person_outline,
                        label:
                            '${users.where((u) => u.roleName == role).length}',
                        color: AppColors.info,
                      ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  for (final action in AppAction.values)
                    _Rule(
                      label: 'action_${action.name}'.tr(),
                      allowed: canDo(role, action),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  final String label;
  final bool allowed;
  const _Rule({required this.label, required this.allowed});

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      value: (allowed ? 'yes' : 'no').tr(),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Icon(allowed ? Icons.check_circle : Icons.remove_circle_outline,
                size: 18, color: allowed ? AppColors.success : muted),
            const SizedBox(width: 10),
            Expanded(
              child:
                  Text(label, style: TextStyle(color: allowed ? null : muted)),
            ),
          ],
        ),
      ),
    );
  }
}
