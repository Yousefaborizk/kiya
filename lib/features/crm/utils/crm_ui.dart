import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../models/crm_models.dart';

const crmCurrencies = ['EGP', 'USD', 'EUR', 'CNY', 'GBP', 'SAR', 'AED'];

/// Keeps numbers, dates and codes in order inside Arabic text.
String _ltr(String text) => '\u2066$text\u2069';

String formatMoney(double value, String currency) =>
    _ltr('${NumberFormat('#,##0.##', 'en').format(value)} $currency');

String formatTotals(Map<String, double> totals) => totals.isEmpty
    ? '0'
    : totals.entries.map((e) => formatMoney(e.value, e.key)).join(' + ');

String formatDay(DateTime d) => DateFormat('dd/MM/yyyy', 'en').format(d);

String formatDayTime(DateTime d) =>
    _ltr(DateFormat('dd/MM/yyyy  hh:mm a', 'en').format(d));

/// What to tell the user when a CRM request fails.
String crmError(Object error) {
  if (error is PostgrestException) {
    // PGRST116: the row did not come back, so nothing was changed.
    if (error.code == 'PGRST116') return 'crm_not_allowed'.tr();
    if (error.code == '42501' && !_isArabic(error.message)) {
      return 'crm_not_allowed'.tr();
    }
    return error.message;
  }
  return 'crm_request_failed'.tr();
}

bool _isArabic(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

void showCrmMessage(BuildContext context, String text,
    {bool isError = false, SnackBarAction? action}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: isError ? AppColors.error : AppColors.success,
      action: action,
      persist: false,
    ));
}

/// Runs [action]; shows the reason and returns false when it fails.
Future<bool> tryCrm(
    BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (e) {
    debugPrint('CRM ERROR: $e');
    if (context.mounted) showCrmMessage(context, crmError(e), isError: true);
    return false;
  }
}

Future<bool> confirmCrm(BuildContext context, String question) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(question),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('cancel'.tr())),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: Text('delete'.tr()),
          ),
        ],
      ),
    ) ??
    false;

Color stageColor(CrmStage stage) => switch (stage.code) {
      'contacted' => const Color(0xFF8B5CF6),
      'quotation' => AppColors.secondary,
      'negotiation' => AppColors.warning,
      _ when stage.isWon => AppColors.success,
      _ when stage.isLost => AppColors.error,
      _ => AppColors.info,
    };

IconData taskIcon(String type) => switch (type) {
      'call' => Icons.call_outlined,
      'meeting' => Icons.groups_outlined,
      'message' => Icons.chat_outlined,
      'email' => Icons.mail_outline,
      'quote' => Icons.request_quote_outlined,
      'other' => Icons.task_alt,
      _ => Icons.update,
    };

IconData sourceIcon(String source) => switch (source) {
      'hunter' => Icons.radar,
      'whatsapp' => Icons.chat,
      'facebook' => Icons.facebook,
      _ => Icons.edit_note,
    };

Color mutedText(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);

class CrmErrorView extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const CrmErrorView({super.key, required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: AppColors.error),
              const SizedBox(height: 12),
              Text(crmError(error), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton(onPressed: onRetry, child: Text('retry'.tr())),
            ],
          ),
        ),
      );
}

/// A small coloured label.
class CrmBadge extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;

  const CrmBadge(
      {super.key, required this.text, required this.color, this.icon});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 12, color: color),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                text,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: color, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      );
}
