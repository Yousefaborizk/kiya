// ═══════════════════════════════════════════════════════════
// lib/widgets/shared/app_shell.dart
// ═══════════════════════════════════════════════════════════
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/access/app_access.dart';
import '../../core/theme/app_theme.dart';
import '../../features/admin/providers/admin_providers.dart';
import '../../providers/current_role_provider.dart';
import 'app_bar_actions.dart';
import 'dynamic_background.dart';
import 'page_parts.dart';

// ═══════════════════════════════════════════════════════════
// AppShell
// ═══════════════════════════════════════════════════════════

/// The background, the side menu and the drawer around every screen.
///
/// The router puts one shell around all signed-in screens, so the menu stays in
/// place while moving between them. A screen may still wrap itself in an
/// AppShell; inside another shell it only returns its child.
class AppShell extends StatefulWidget {
  final Widget child;
  final String currentRoute;

  const AppShell({
    super.key,
    required this.child,
    required this.currentRoute,
  });

  static AppShellState? of(BuildContext context) {
    return context.findRootAncestorStateOfType<AppShellState>();
  }

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late final bool _isNested =
      context.findAncestorStateOfType<AppShellState>() != null;

  void openDrawer() {
    _scaffoldKey.currentState?.openDrawer();
  }

  @override
  Widget build(BuildContext context) {
    if (_isNested) return widget.child;

    final isMobile = MediaQuery.sizeOf(context).width < 900;

    return DynamicBackground(
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: Colors.transparent,
        drawer: isMobile
            ? Drawer(
                backgroundColor: Colors.transparent,
                child: AppSidebar(
                  currentRoute: widget.currentRoute,
                  isMobile: true,
                ),
              )
            : null,
        body: Row(
          children: [
            if (!isMobile)
              AppSidebar(currentRoute: widget.currentRoute, isMobile: false),
            // The key keeps the open screen when the window crosses the width
            // at which the menu becomes a drawer.
            Expanded(key: const ValueKey('page'), child: widget.child),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════
// Helper — استخدمه من أي شاشة
// ═══════════════════════════════════════════════════════════
void openAppDrawer(BuildContext context) {
  AppShell.of(context)?.openDrawer();
}

/// The button at the start of a title bar: the menu on the screens of the side
/// menu, and a way back on a screen that was opened from another one.
Widget? pageLeading(BuildContext context) {
  final path = GoRouterState.of(context).uri.path;
  if (Navigator.of(context).canPop() && activeMenuRoute(path) != path) {
    return const BackButton();
  }
  if (MediaQuery.sizeOf(context).width >= 900) return null;
  return IconButton(
    icon: const Icon(Icons.menu),
    tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
    onPressed: () => openAppDrawer(context),
  );
}

// ═══════════════════════════════════════════════════════════
// عناصر القائمة
// ═══════════════════════════════════════════════════════════
class _MenuItem {
  final String titleKey;
  final String route;
  final IconData icon;
  const _MenuItem(this.titleKey, this.route, this.icon);
}

class _MenuGroup {
  final String? titleKey;
  final List<_MenuItem> items;
  const _MenuGroup(this.titleKey, this.items);
}

const _menu = [
  _MenuGroup(null, [
    _MenuItem('nav_dashboard', '/dashboard', Icons.space_dashboard_outlined),
    _MenuItem('ai_assistant', '/ai-assistant', Icons.auto_awesome),
  ]),
  _MenuGroup('nav_sales', [
    _MenuItem('nav_invoices', '/sales', Icons.receipt_long_outlined),
    _MenuItem('nav_customers', '/sales/customers', Icons.groups_outlined),
    _MenuItem('nav_crm_pipeline', '/crm/pipeline', Icons.view_kanban_outlined),
    _MenuItem('nav_crm_tasks', '/crm/tasks', Icons.task_alt),
    _MenuItem('nav_crm_leads', '/crm/leads', Icons.person_search_outlined),
    _MenuItem('ai_business_hunter', '/ai-business-hunter', Icons.track_changes),
  ]),
  _MenuGroup('nav_group_products', [
    _MenuItem('nav_products', '/products', Icons.inventory_2_outlined),
    _MenuItem(
        'nav_categories', '/products/categories', Icons.category_outlined),
    _MenuItem('nav_warehouses', '/inventory', Icons.warehouse_outlined),
    _MenuItem('nav_stock', '/inventory/stock', Icons.inventory_outlined),
    _MenuItem(
        'nav_transactions', '/inventory/transactions', Icons.swap_horiz),
  ]),
  _MenuGroup('nav_group_finance', [
    _MenuItem('nav_payments', '/payments', Icons.payments_outlined),
    _MenuItem('nav_expenses', '/expenses', Icons.receipt_outlined),
    _MenuItem('nav_accounting', '/accounting', Icons.calculate_outlined),
    _MenuItem('nav_reports', '/reports', Icons.bar_chart_outlined),
  ]),
  _MenuGroup('nav_group_messages', [
    _MenuItem('nav_social_media', '/social-media', Icons.forum_outlined),
    _MenuItem('whatsapp_admin', '/whatsapp-admin',
        Icons.admin_panel_settings_outlined),
  ]),
  _MenuGroup('nav_group_people', [
    _MenuItem('nav_employees_list', '/employees', Icons.badge_outlined),
    _MenuItem('nav_job_titles', '/job-titles', Icons.work_outline),
    _MenuItem('nav_departments', '/departments', Icons.account_tree_outlined),
    _MenuItem('nav_branches', '/branches', Icons.store_outlined),
    _MenuItem('activity_dashboard', '/activity-dashboard', Icons.insights),
  ]),
  _MenuGroup('nav_group_admin', [
    _MenuItem('nav_users', '/users', Icons.manage_accounts_outlined),
    _MenuItem('nav_roles', '/roles', Icons.security_outlined),
    _MenuItem('nav_audit_logs', '/audit-logs', Icons.history),
    _MenuItem('nav_settings', '/settings', Icons.settings_outlined),
  ]),
];

/// The menu entry that [location] belongs to: the longest route it starts with.
String? activeMenuRoute(String location) {
  String? best;
  for (final item in _menu.expand((g) => g.items)) {
    final matches =
        location == item.route || location.startsWith('${item.route}/');
    if (matches && item.route.length > (best?.length ?? 0)) best = item.route;
  }
  return best;
}

// ═══════════════════════════════════════════════════════════
// AppSidebar — شفاف في الدارك، كحلي صريح في اللايت
// ═══════════════════════════════════════════════════════════
class AppSidebar extends ConsumerWidget {
  final String currentRoute;
  final bool isMobile;

  const AppSidebar({
    super.key,
    required this.currentRoute,
    required this.isMobile,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final role = ref.watch(currentRoleProvider);
    final company = ref.watch(companyNameProvider);
    final active = activeMenuRoute(currentRoute);

    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.15);

    return Container(
      width: 272,
      decoration: BoxDecoration(
        // Solid behind a drawer, where the page would show through.
        color: isDark
            ? (isMobile ? AppColors.backgroundDark : const Color(0x3D000000))
            : AppColors.primary,
        border: BorderDirectional(end: BorderSide(color: borderColor)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 20, 8, 16),
              child: Row(
                children: [
                  Image.asset(
                    'assets/images/logo.webp',
                    width: 42,
                    height: 42,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => const Icon(
                      Icons.business_center,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      company,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  if (isMobile)
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white70),
                      tooltip:
                          MaterialLocalizations.of(context).closeButtonTooltip,
                      onPressed: () => Navigator.pop(context),
                    ),
                ],
              ),
            ),
            Divider(color: borderColor, height: 1),
            Expanded(
              child: ListView(
                key: const PageStorageKey('sidebar'),
                padding: const EdgeInsets.symmetric(vertical: 12),
                children: [
                  for (final group in _menu)
                    ..._buildGroup(context, group, role, active),
                ],
              ),
            ),
            Divider(color: borderColor, height: 1),
            if (isMobile)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: LanguageAndThemeButtons(color: Colors.white70),
              ),
            _UserTile(isMobile: isMobile),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildGroup(
    BuildContext context,
    _MenuGroup group,
    String? role,
    String? active,
  ) {
    final items = group.items.where((i) => canOpen(role, i.route)).toList();
    if (items.isEmpty) return const [];
    return [
      if (group.titleKey != null)
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(28, 16, 16, 6),
          child: Text(
            group.titleKey!.tr(),
            style: const TextStyle(
              color: Colors.white54,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      for (final item in items)
        _NavTile(
          item: item,
          isActive: item.route == active,
          onTap: () {
            if (isMobile) Navigator.pop(context);
            context.go(item.route);
          },
        ),
    ];
  }
}

class _NavTile extends StatelessWidget {
  final _MenuItem item;
  final bool isActive;
  final VoidCallback onTap;

  const _NavTile({
    required this.item,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: isActive
            ? AppColors.secondary.withValues(alpha: 0.16)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          hoverColor: Colors.white.withValues(alpha: 0.06),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  item.icon,
                  color: isActive ? AppColors.secondary : Colors.white60,
                  size: 20,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    item.titleKey.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isActive ? Colors.white : Colors.white70,
                      fontSize: 14,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Who is signed in, with the way to the profile and to sign out.
class _UserTile extends ConsumerWidget {
  final bool isMobile;
  const _UserTile({required this.isMobile});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider).valueOrNull;
    final role = ref.watch(currentRoleProvider);

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                if (isMobile) Navigator.pop(context);
                context.go('/profile');
              },
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    UserAvatar(
                      initial: profile?.initial ?? '…',
                      url: profile?.avatarUrl,
                      radius: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile?.fullName ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            role == null ? '' : 'role_$role'.tr(),
                            style: const TextStyle(
                                color: Colors.white60, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout_rounded,
                color: Colors.white70, size: 20),
            tooltip: 'logout'.tr(),
            onPressed: () async {
              final confirmed = await confirmAction(
                context,
                title: 'logout'.tr(),
                message: 'logout_confirm'.tr(),
                action: 'logout'.tr(),
              );
              if (confirmed) await Supabase.instance.client.auth.signOut();
            },
          ),
        ],
      ),
    );
  }
}

/// Stands in for a screen the signed-in role may not open.
class AccessGate extends ConsumerWidget {
  final String location;
  final Widget child;

  const AccessGate({super.key, required this.location, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentProfileProvider);
    // If the profile cannot be read the screen opens, and the database decides.
    if (profile.hasError && !profile.hasValue) return child;
    if (!profile.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    final role = ref.watch(currentRoleProvider);
    if (canOpen(role, location)) return child;

    return AppPage(
      route: location,
      title: '',
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(role == null ? Icons.hourglass_empty : Icons.lock_outline,
                  size: 64, color: AppColors.secondary),
              const SizedBox(height: 16),
              Text(
                (role == null ? 'no_role_title' : 'no_access_title').tr(),
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                (role == null ? 'no_role_message' : 'no_access_message').tr(),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              OutlinedButton(
                onPressed: () => role == null
                    ? ref.invalidate(currentProfileProvider)
                    : context.go('/dashboard'),
                child: Text((role == null ? 'refresh' : 'nav_dashboard').tr()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
