import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/language_provider.dart';
import '../../providers/theme_provider.dart';

class AppBarActions extends ConsumerWidget {
  const AppBarActions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final language = ref.watch(languageProvider);
    
    // 👇 بنشوف الوضع الحالي (فاتح ولا غامق)
    final isDark = Theme.of(context).brightness == Brightness.dark;
    
    // 👇 بنحدد اللون (أسود في اللايت، أبيض في الدارك)
    final iconColor = isDark ? Colors.white : Colors.black87;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // ── Language Switcher ─────────────────────────────
        PopupMenuButton<String>(
          tooltip: 'language'.tr(),
          onSelected: (code) async {
            await ref.read(languageProvider.notifier).changeLanguage(code);
            if (context.mounted) {
              await context.setLocale(Locale(code));
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'ar', child: Text('🇪🇬 العربية')),
            PopupMenuItem(value: 'en', child: Text('🇬🇧 English')),
            PopupMenuItem(value: 'zh', child: Text('🇨🇳 中文')),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.language,
                  color: iconColor, // 👈 اللون بيتغير حسب الوضع
                  size: 20,
                ),
                const SizedBox(width: 4),
                Text(
                  language.languageCode.toUpperCase(),
                  style: TextStyle(
                    color: iconColor, // 👈 اللون بيتغير حسب الوضع
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
        // ── Theme Switcher ────────────────────────────────
        IconButton(
          tooltip: themeMode == ThemeMode.dark
              ? 'light_mode'.tr()
              : 'dark_mode'.tr(),
          icon: Icon(
            themeMode == ThemeMode.dark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
            color: iconColor, // 👈 اللون بيتغير حسب الوضع
          ),
          onPressed: () {
            ref.read(themeModeProvider.notifier).toggleTheme();
          },
        ),
      ],
    );
  }
}