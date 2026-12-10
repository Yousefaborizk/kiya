import 'dart:math';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_theme.dart';

final GlobalKey<ScaffoldState> appScaffoldKey = GlobalKey<ScaffoldState>();

// ==========================================
// 👇 كلاس رسم الخطوط (أخف وأسرع)
// ==========================================
class DynamicLinesPainter extends CustomPainter {
  final double animationValue;
  final Color gridColor;
  final Color glowColor;
  final bool isDark;
  final Color backgroundColor;

  DynamicLinesPainter({
    required this.animationValue,
    required this.gridColor,
    required this.glowColor,
    required this.isDark,
    required this.backgroundColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. رسم لون الخلفية
    final bgPaint = Paint()..color = backgroundColor;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), bgPaint);

    final double spacing = 120.0; // مسافات أوسع = خطوط أقل = أداء أحسن
    final double offset = (animationValue * spacing) % spacing;

    // 2. رسم الخطوط
    final linePaint = Paint()
      ..color = gridColor 
      ..strokeWidth = isDark ? 1.0 : 1.2;

    // 3. التوهج
    final glowPaint = Paint()
      ..color = glowColor.withValues(alpha: isDark ? 0.6 : 0.15) 
      ..strokeWidth = isDark ? 3.0 : 2.0 
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, isDark ? 6.0 : 4.0);

    // --- خطوط طولية ---
    for (double x = -spacing; x < size.width + spacing; x += spacing) {
      final currentX = x + offset;
      canvas.drawLine(Offset(currentX, 0), Offset(currentX, size.height), linePaint);
      
      final glowProgress = (animationValue * 2) % 1.0; 
      final glowY = size.height * glowProgress;
      canvas.drawLine(Offset(currentX, glowY - 100), Offset(currentX, glowY), glowPaint);
    }

    // --- خطوط عرضية ---
    for (double y = -spacing; y < size.height + spacing; y += spacing) {
      final currentY = y + offset;
      canvas.drawLine(Offset(0, currentY), Offset(size.width, currentY), linePaint);
      
      final glowProgress = (animationValue * 2) % 1.0;
      final glowX = size.width * glowProgress;
      canvas.drawLine(Offset(glowX - 100, currentY), Offset(glowX, currentY), glowPaint);
    }
  }

  @override
  bool shouldRepaint(covariant DynamicLinesPainter oldDelegate) {
    // 👇 بنعيد الرسم بس لو القيمة اتغيرت
    return oldDelegate.animationValue != animationValue;
  }
}

// ==========================================
// 👇 Widget الخلفية الديناميكية
// ==========================================
class DynamicBackground extends StatefulWidget {
  final Widget child;
  const DynamicBackground({super.key, required this.child});

  @override
  State<DynamicBackground> createState() => _DynamicBackgroundState();
}

class _DynamicBackgroundState extends State<DynamicBackground>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 30), // حركة بطيئة جداً
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    
    final gridColor = isDark 
        ? Colors.white.withValues(alpha: 0.05) 
        : AppColors.primary.withValues(alpha: 0.1); 

    final glowColor = isDark 
        ? AppColors.secondary 
        : const Color(0xFF1D4ED8);

    final backgroundColor = isDark ? AppColors.backgroundDark : AppColors.backgroundLight;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return CustomPaint(
          painter: DynamicLinesPainter(
            animationValue: _controller.value,
            gridColor: gridColor,
            glowColor: glowColor,
            isDark: isDark,
            backgroundColor: backgroundColor,
          ),
          child: widget.child,
        );
      },
    );
  }
}

// ==========================================
// 👇 AppShell الرئيسي
// ==========================================
class AppShell extends StatelessWidget {
  final Widget child;
  final String currentRoute;

  const AppShell({
    super.key,
    required this.child,
    required this.currentRoute,
  });

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.of(context).size.width < 900;

    if (isMobile) {
      return Scaffold(
        key: appScaffoldKey,
        backgroundColor: Colors.transparent, // شفاف عشان الخلفية تبان
        drawer: Drawer(
          child: AppSidebar(currentRoute: currentRoute, isMobile: true),
        ),
        body: DynamicBackground(child: child),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent, // شفاف عشان الخلفية تبان
      body: DynamicBackground(
        child: Row(
          children: [
            AppSidebar(currentRoute: currentRoute, isMobile: false),
            Expanded(
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

void openAppDrawer() {
  appScaffoldKey.currentState?.openDrawer();
}

// ═══════════════════════════════════════════════════════════
// AppSidebar (نفس الكود القديم)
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
    return Container(
      width: 280,
      decoration: const BoxDecoration(
        color: AppColors.primary, 
        border: Border(
          right: BorderSide(
            color: Colors.white12,
            width: 1,
          ),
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
          Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),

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
                    _SubItem(titleKey: 'nav_employees_list', route: '/employees'),
                    _SubItem(titleKey: 'nav_job_titles', route: '/job-titles'),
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
                    _SubItem(titleKey: 'nav_warehouses', route: '/inventory'),
                    _SubItem(titleKey: 'nav_stock', route: '/inventory/stock'),
                    _SubItem(titleKey: 'nav_transactions', route: '/inventory/transactions'),
                  ],
                ),
                _ExpandableNavItem(
                  titleKey: 'nav_sales',
                  icon: Icons.point_of_sale_outlined,
                  currentRoute: currentRoute,
                  isMobile: isMobile,
                  subItems: const [
                    _SubItem(titleKey: 'nav_invoices', route: '/sales'),
                    _SubItem(titleKey: 'nav_customers', route: '/sales/customers'),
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
          Divider(color: Colors.white.withValues(alpha: 0.08), height: 1),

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
                      child: Text('logout'.tr(), style: const TextStyle(color: Colors.red)),
                    ),
                  ],
                ),
              );

              if (confirm == true) {
                await Supabase.instance.client.auth.signOut();
              }
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Row(
                children: [
                  const Icon(Icons.logout_rounded, color: Colors.white70, size: 20),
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
              color: isActive ? Colors.white.withValues(alpha: 0.08) : Colors.transparent,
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
                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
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
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Icon(
                      widget.icon,
                      color: isAnyChildActive ? AppColors.secondary : Colors.white54,
                      size: 20,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        widget.titleKey.tr(),
                        style: TextStyle(
                          color: isAnyChildActive ? Colors.white : Colors.white70,
                          fontSize: 14,
                          fontWeight: isAnyChildActive ? FontWeight.w600 : FontWeight.w500,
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
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Text(
                        sub.titleKey.tr(),
                        style: TextStyle(
                          color: isSubActive ? AppColors.secondary : Colors.white54,
                          fontSize: 13,
                          fontWeight: isSubActive ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          crossFadeState: _isExpanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 250),
        ),
      ],
    );
  }
}