// ═══════════════════════════════════════════════════════════
// lib/widgets/shared/app_shell.dart
// ═══════════════════════════════════════════════════════════
import 'dart:ui';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_theme.dart';
import 'dynamic_background.dart';

// ═══════════════════════════════════════════════════════════
// AppShell
// ═══════════════════════════════════════════════════════════
class AppShell extends StatefulWidget {
  final Widget child;
  final String currentRoute;

  const AppShell({
    super.key,
    required this.child,
    required this.currentRoute,
  });

  static AppShellState? of(BuildContext context) {
    return context.findAncestorStateOfType<AppShellState>();
  }

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  void openDrawer() {
    _scaffoldKey.currentState?.openDrawer();
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 900;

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
        body: isMobile
            ? widget.child
            : Row(
                children: [
                  AppSidebar(
                    currentRoute: widget.currentRoute,
                    isMobile: false,
                  ),
                  Expanded(child: widget.child),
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

// ═══════════════════════════════════════════════════════════
// AppSidebar — زجاجي في الدارك، كحلي صريح في اللايت
// ═══════════════════════════════════════════════════════════
class AppSidebar extends StatelessWidget {
  final String currentRoute;
  final bool isMobile;

  const AppSidebar({
    super.key,
    required this.currentRoute,
    required this.isMobile,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final sidebarColor = isDark
        ? Colors.black.withValues(alpha: 0.15)
        : AppColors.primary;

    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.15);

    final content = Container(
      width: 280,
      decoration: BoxDecoration(
        color: sidebarColor,
        border: Border(
          right: BorderSide(color: borderColor, width: 1),
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Row(
              children: [
                Image.asset(
                  'assets/images/logo.webp',
                  width: 44,
                  height: 44,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) => const Icon(
                    Icons.business_center,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 14),
                const Text(
                  'KIYA LIGHTING',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    letterSpacing: 0.5,
                  ),
                ),
                const Spacer(),
                if (isMobile)
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white70),
                    onPressed: () => Navigator.pop(context),
                  ),
              ],
            ),
          ),
          Divider(color: borderColor, height: 1),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 16),
              children: [
                _NavItem(
                  titleKey: 'nav_dashboard',
                  icon: Icons.dashboard_outlined,
                  route: '/dashboard',
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                ),
                _ExpandableNavItem(
                  titleKey: 'nav_employees',
                  icon: Icons.people_outline,
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                  subItems: const [
                    _SubItem(
                        titleKey: 'nav_employees_list',
                        route: '/employees'),
                    _SubItem(
                        titleKey: 'nav_job_titles', route: '/job-titles'),
                  ],
                ),
                _NavItem(
                  titleKey: 'nav_products',
                  icon: Icons.inventory_2_outlined,
                  route: '/products',
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                ),
                _ExpandableNavItem(
                  titleKey: 'nav_inventory',
                  icon: Icons.warehouse_outlined,
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                  subItems: const [
                    _SubItem(
                        titleKey: 'nav_warehouses', route: '/inventory'),
                    _SubItem(
                        titleKey: 'nav_stock', route: '/inventory/stock'),
                    _SubItem(
                        titleKey: 'nav_transactions',
                        route: '/inventory/transactions'),
                  ],
                ),
                _ExpandableNavItem(
                  titleKey: 'nav_sales',
                  icon: Icons.point_of_sale_outlined,
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                  subItems: const [
                    _SubItem(titleKey: 'nav_invoices', route: '/sales'),
                    _SubItem(
                        titleKey: 'nav_customers',
                        route: '/sales/customers'),
                    _SubItem(
                        titleKey: 'nav_crm_pipeline', route: '/crm/pipeline'),
                    _SubItem(titleKey: 'nav_crm_tasks', route: '/crm/tasks'),
                    _SubItem(titleKey: 'nav_crm_leads', route: '/crm/leads'),
                  ],
                ),
                _NavItem(
                  titleKey: 'nav_accounting',
                  icon: Icons.calculate_outlined,
                  route: '/accounting',
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                ),
                _NavItem(
                  titleKey: 'nav_reports',
                  icon: Icons.bar_chart_outlined,
                  route: '/reports',
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                ),
                _NavItem(
                  titleKey: 'ai_business_hunter',
                  icon: Icons.track_changes,
                  route: '/ai-business-hunter',
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                ),
                _NavItem(
                  titleKey: 'ai_assistant',
                  icon: Icons.auto_awesome,
                  route: '/ai-assistant',
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                ),
                _NavItem(
                  titleKey: 'nav_social_media',
                  icon: Icons.forum_outlined,
                  route: '/social-media',
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                ),
                _NavItem(
                  titleKey: 'whatsapp_admin',
                  icon: Icons.admin_panel_settings_outlined,
                  route: '/whatsapp-admin',
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                ),
                _NavItem(
                  titleKey: 'nav_settings',
                  icon: Icons.settings_outlined,
                  route: '/settings',
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                ),
              ],
            ),
          ),
          Divider(color: borderColor, height: 1),

          InkWell(
            onTap: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text('logout'.tr()),
                  content: Text('logout_confirm'.tr()),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text('cancel'.tr()),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text('logout'.tr(),
                          style: const TextStyle(color: Colors.red)),
                    ),
                  ],
                ),
              );

              if (confirm == true) {
                await Supabase.instance.client.auth.signOut();
              }
            },
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Row(
                children: [
                  const Icon(Icons.logout_rounded,
                      color: Colors.white70, size: 20),
                  const SizedBox(width: 16),
                  Text(
                    'logout'.tr(),
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    if (isDark) {
      return ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
          child: content,
        ),
      );
    }

    return content;
  }
}

class _NavItem extends StatelessWidget {
  final String titleKey;
  final IconData icon;
  final String route;
  final String currentRoute;
  final bool isMobile;

  const _NavItem({
    required this.titleKey,
    required this.icon,
    required this.route,
    required this.currentRoute,
    required this.isMobile,
  });

  @override
  Widget build(BuildContext context) {
    final isActive = currentRoute == route || currentRoute == '$route/';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            if (isMobile) Navigator.pop(context);
            context.go(route);
          },
          borderRadius: BorderRadius.circular(8),
          hoverColor: Colors.white.withValues(alpha: 0.04),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: isActive
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  color: isActive ? AppColors.secondary : Colors.white54,
                  size: 20,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    titleKey.tr(),
                    style: TextStyle(
                      color: isActive ? Colors.white : Colors.white70,
                      fontSize: 14,
                      fontWeight:
                          isActive ? FontWeight.w600 : FontWeight.w500,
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

class _SubItem {
  final String titleKey;
  final String route;
  const _SubItem({required this.titleKey, required this.route});
}

class _ExpandableNavItem extends StatefulWidget {
  final String titleKey;
  final IconData icon;
  final String currentRoute;
  final bool isMobile;
  final List<_SubItem> subItems;

  const _ExpandableNavItem({
    required this.titleKey,
    required this.icon,
    required this.currentRoute,
    required this.isMobile,
    required this.subItems,
  });

  @override
  State<_ExpandableNavItem> createState() => _ExpandableNavItemState();
}

class _ExpandableNavItemState extends State<_ExpandableNavItem> {
  bool _isExpanded = false;

  bool get _hasActiveChild => widget.subItems.any(
        (sub) =>
            widget.currentRoute == sub.route ||
            widget.currentRoute.startsWith('${sub.route}/'),
      );

  @override
  void initState() {
    super.initState();
    _isExpanded = _hasActiveChild;
  }

  @override
  void didUpdateWidget(covariant _ExpandableNavItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentRoute != oldWidget.currentRoute && _hasActiveChild) {
      setState(() => _isExpanded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAnyChildActive = _hasActiveChild;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => setState(() => _isExpanded = !_isExpanded),
              borderRadius: BorderRadius.circular(8),
              hoverColor: Colors.white.withValues(alpha: 0.04),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Icon(
                      widget.icon,
                      color: isAnyChildActive
                          ? AppColors.secondary
                          : Colors.white54,
                      size: 20,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        widget.titleKey.tr(),
                        style: TextStyle(
                          color: isAnyChildActive
                              ? Colors.white
                              : Colors.white70,
                          fontSize: 14,
                          fontWeight: isAnyChildActive
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                    AnimatedRotation(
                      turns: _isExpanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: const Icon(
                        Icons.expand_more,
                        color: Colors.white30,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedCrossFade(
          firstChild: const SizedBox.shrink(),
          secondChild: Padding(
            padding: const EdgeInsets.only(left: 32, right: 16, bottom: 8),
            child: Column(
              children: widget.subItems.map((sub) {
                final isSubActive = widget.currentRoute == sub.route;
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      if (widget.isMobile) Navigator.pop(context);
                      context.go(sub.route);
                    },
                    borderRadius: BorderRadius.circular(8),
                    hoverColor: Colors.white.withValues(alpha: 0.04),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      child: Text(
                        sub.titleKey.tr(),
                        style: TextStyle(
                          color: isSubActive
                              ? AppColors.secondary
                              : Colors.white54,
                          fontSize: 13,
                          fontWeight: isSubActive
                              ? FontWeight.w600
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          crossFadeState: _isExpanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 250),
        ),
      ],
    );
  }
}