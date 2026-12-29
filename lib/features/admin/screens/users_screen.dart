import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/shared/page_parts.dart';
import '../models/app_user.dart';
import '../providers/admin_providers.dart';

class UsersScreen extends ConsumerStatefulWidget {
  const UsersScreen({super.key});

  @override
  ConsumerState<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends ConsumerState<UsersScreen> {
  String _search = '';

  bool _matches(AppUser u) {
    final q = _search.trim().toLowerCase();
    return q.isEmpty ||
        [u.fullName, u.email, u.phone]
            .any((t) => (t ?? '').toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      route: '/users',
      title: 'nav_users'.tr(),
      actions: [
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'refresh'.tr(),
          onPressed: () => ref.invalidate(usersListProvider),
        ),
      ],
      fab: FloatingActionButton.extended(
        onPressed: () => context.push('/users/new'),
        icon: const Icon(Icons.person_add_alt),
        label: Text('user_add'.tr()),
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          children: [
            TextField(
              decoration: InputDecoration(
                hintText: 'user_search_hint'.tr(),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: AsyncBody(
                value: ref.watch(usersListProvider),
                onRetry: () => ref.invalidate(usersListProvider),
                builder: (all) {
                  final users = all.where(_matches).toList();
                  if (users.isEmpty) {
                    return EmptyStateWidget(
                        icon: Icons.person_search, title: 'no_data'.tr());
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.only(bottom: 88),
                    itemCount: users.length,
                    itemBuilder: (context, i) {
                      final u = users[i];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          onTap: () => context.push('/users/${u.id}/edit'),
                          leading:
                              UserAvatar(initial: u.initial, url: u.avatarUrl),
                          title: Text(u.fullName,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(u.email ?? u.phone ?? '',
                              overflow: TextOverflow.ellipsis),
                          trailing: !u.isActive
                              ? StatusChip(
                                  label: 'user_disabled'.tr(),
                                  color: AppColors.error)
                              : u.roleName == null
                                  ? StatusChip(
                                      label: 'user_no_role'.tr(),
                                      color: AppColors.warning)
                                  : StatusChip(
                                      label: 'role_${u.roleName}'.tr(),
                                      color: AppColors.info),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
