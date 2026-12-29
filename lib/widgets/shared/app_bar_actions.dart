import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/notifications/widgets/notification_bell.dart';
import '../../providers/language_provider.dart';
import '../../providers/theme_provider.dart';

/// Notifications, language and theme. On a phone the last two are in the menu.
class AppBarActions extends StatelessWidget {
  const AppBarActions({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const NotificationBell(),
        if (MediaQuery.sizeOf(context).width >= 600)
          const LanguageAndThemeButtons(),
        const SizedBox(width: 4),
      ],
    );
  }
}

class LanguageAndThemeButtons extends ConsumerWidget {
  final Color? color;
  const LanguageAndThemeButtons({super.key, this.color});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final iconColor = color ?? Theme.of(context).colorScheme.onSurface;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupMenuButton<String>(
          tooltip: 'language'.tr(),
          onSelected: (code) => changeAppLanguage(context, ref, code),
          itemBuilder: (context) => [
            for (final l in appLanguages.entries)
              PopupMenuItem(value: l.key, child: Text(l.value)),
          ],
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.language, color: iconColor, size: 20),
                const SizedBox(width: 4),
                Text(
                  context.locale.languageCode.toUpperCase(),
                  style: TextStyle(
                    color: iconColor,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
        IconButton(
          tooltip: isDark ? 'light_mode'.tr() : 'dark_mode'.tr(),
          icon: Icon(
            isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            color: iconColor,
          ),
          onPressed: () => ref
              .read(themeModeProvider.notifier)
              .setTheme(isDark ? ThemeMode.light : ThemeMode.dark),
        ),
      ],
    );
  }
}

const appLanguages = {'ar': 'العربية', 'en': 'English', 'zh': '中文'};

Future<void> changeAppLanguage(
  BuildContext context,
  WidgetRef ref,
  String code,
) async {
  await ref.read(languageProvider.notifier).changeLanguage(code);
  if (context.mounted) await context.setLocale(Locale(code));
}
