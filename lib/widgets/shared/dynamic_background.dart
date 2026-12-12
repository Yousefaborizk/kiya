// ═══════════════════════════════════════════════════════════
// lib/widgets/shared/dynamic_background.dart
// ═══════════════════════════════════════════════════════════
import 'dart:math';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// خلفية متحركة:
/// - أزرق غامق رايق (في الدارك) / أزرق فاتح ناعم (في اللايت)
/// - شبكة (خطوط بالطول وبالعرض) بتتحرك ببطء
/// - تقاطعات الشبكة بتنور وتطفي
/// - وميض (وميض ضوئي بيمايل)
/// - نجوم صغيرة بتلمع
class DynamicBackground extends StatefulWidget {
  final Widget child;
  const DynamicBackground({super.key, required this.child});

  @override
  State<DynamicBackground> createState() => _DynamicBackgroundState();
}

class _DynamicBackgroundState extends State<DynamicBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final List<_Star> _stars = [];
  final Random _rand = Random();

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 20),
    )..repeat();

    for (int i = 0; i < 60; i++) {
      _stars.add(_Star(
        x: _rand.nextDouble(),
        y: _rand.nextDouble(),
        radius: 0.5 + _rand.nextDouble() * 1.6,
        twinkleSpeed: 0.4 + _rand.nextDouble() * 1.8,
        offset: _rand.nextDouble() * 2 * pi,
      ));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseTheme = Theme.of(context);

    // 👇 تدرج لوني: أزرق غامق → أزرق أغمق (في الدارك)
    //    أو أزرق فاتح → رمادي فاتح (في اللايت)
    final gradientColors = isDark
        ? const [Color(0xFF0A1A33), Color(0xFF132D52), Color(0xFF0A1A33)]
        : const [
            Color(0xFFF0F4F8),
            Color(0xFFE2EBF5),
            Color(0xFFF0F4F8),
          ];

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradientColors,
            ),
          ),
          child: CustomPaint(
            painter: _GridBackgroundPainter(
              progress: _controller.value,
              isDark: isDark,
              stars: _stars,
            ),
            child: Theme(
              data: baseTheme.copyWith(
                scaffoldBackgroundColor: Colors.transparent,
                appBarTheme: baseTheme.appBarTheme.copyWith(
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  shadowColor: Colors.transparent,
                ),
              ),
              child: widget.child,
            ),
          ),
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════
// Painter — شبكة + نبض + وميض + نجوم
// ═══════════════════════════════════════════════════════════
class _GridBackgroundPainter extends CustomPainter {
  final double progress;
  final bool isDark;
  final List<_Star> stars;

  _GridBackgroundPainter({
    required this.progress,
    required this.isDark,
    required this.stars,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // ── 1) الوميض الكبير (نبض لوني أزرق) ───────────────
    final glowT = (sin(progress * 2 * pi) + 1) / 2;
    // في الدارك: أزرق سماوي بيلمع / في اللايت: أزرق ناعم
    final glowColor = isDark
        ? const Color(0xFF3B82F6).withValues(alpha: 0.05 + glowT * 0.10)
        : const Color(0xFF3B82F6).withValues(alpha: 0.03 + glowT * 0.05);

    final glowPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment(
          sin(progress * 2 * pi) * 0.5,
          cos(progress * 2 * pi) * 0.5,
        ),
        radius: 1.3,
        colors: [glowColor, Colors.transparent],
      ).createShader(Offset.zero & size);

    canvas.drawRect(Offset.zero & size, glowPaint);

    // ── 2) الشبكة (خطوط بالطول وبالعرض) ───────────────
    // في الدارك: أزرق فاتح شفاف / في اللايت: أزرق غامق شفاف
    final gridColor = isDark
        ? const Color(0xFF64B5F6).withValues(alpha: 0.08)
        : const Color(0xFF0B192C).withValues(alpha: 0.05);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    const spacing = 60.0;
    final shiftX = (progress * spacing * 2) % spacing;
    final shiftY = (progress * spacing * 2) % spacing;

    // خطوط عمودية
    for (double x = -spacing + shiftX; x < size.width + spacing; x += spacing) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    // خطوط أفقية
    for (double y = -spacing + shiftY; y < size.height + spacing; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // ── 3) تقاطعات الشبكة بتنور وتطفي (النبض) ─────────
    // في الدارك: أزرق سماوي / في اللايت: أزرق غامق
    final pulseColor = isDark
        ? const Color(0xFF64B5F6)
        : const Color(0xFF1A365D);

    for (double x = -spacing + shiftX; x < size.width + spacing; x += spacing) {
      for (double y = -spacing + shiftY;
          y < size.height + spacing;
          y += spacing) {
        final phase = (x / size.width + y / size.height) * 2 * pi;
        final pulse =
            (sin(progress * 2 * pi * 1.5 + phase) + 1) / 2;
        final alpha = 0.05 + pulse * (isDark ? 0.55 : 0.30);

        final dotPaint = Paint()
          ..color = pulseColor.withValues(alpha: alpha)
          ..style = PaintingStyle.fill;

        canvas.drawCircle(
          Offset(x, y),
          1.8 + pulse * 1.2,
          dotPaint,
        );
      }
    }

    // ── 4) نجوم صغيرة بتلمع ────────────────────────────
    final starColor = isDark ? Colors.white : const Color(0xFF0B192C);

    for (final star in stars) {
      final twinkle =
          (sin(progress * 2 * pi * star.twinkleSpeed + star.offset) + 1) / 2;
      final opacity = 0.08 + twinkle * (isDark ? 0.55 : 0.22);

      final paint = Paint()
        ..color = starColor.withValues(alpha: opacity)
        ..style = PaintingStyle.fill;

      canvas.drawCircle(
        Offset(star.x * size.width, star.y * size.height),
        star.radius,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GridBackgroundPainter old) =>
      old.progress != progress || old.isDark != isDark;
}

class _Star {
  final double x;
  final double y;
  final double radius;
  final double twinkleSpeed;
  final double offset;

  _Star({
    required this.x,
    required this.y,
    required this.radius,
    required this.twinkleSpeed,
    required this.offset,
  });
}