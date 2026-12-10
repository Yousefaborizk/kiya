import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../utils/unit_translator.dart';

class TransactionCard extends StatelessWidget {
  final String productName;
  final String? productCode;
  final String warehouseName;
  final String transactionType;
  final double quantity;
  final String unit;
  final DateTime createdAt;

  const TransactionCard({
    super.key,
    required this.productName,
    this.productCode,
    required this.warehouseName,
    required this.transactionType,
    required this.quantity,
    this.unit = 'قطعة',
    required this.createdAt,
  });

  Color _typeColor(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    switch (transactionType) {
      case 'in':
        return AppColors.success;
      case 'out':
        return AppColors.error;
      case 'adjustment':
        return AppColors.warning;
      default:
        return Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);
    }
  }

  String _typeLabel() {
    switch (transactionType) {
      case 'in':
        return 'in'.tr();
      case 'out':
        return 'out'.tr();
      case 'adjustment':
        return 'adjustment'.tr();
      default:
        return transactionType;
    }
  }

  IconData _typeIcon() {
    switch (transactionType) {
      case 'in':
        return Icons.arrow_downward;
      case 'out':
        return Icons.arrow_upward;
      case 'adjustment':
        return Icons.tune;
      default:
        return Icons.swap_horiz;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final secondaryTextColor = theme.colorScheme.onSurface.withValues(alpha: 0.6);
    final typeColor = _typeColor(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      // 👇 نستخدم لون الكارت من الـ Theme
      color: theme.cardColor,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            // ── الأيقونة ──
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: typeColor.withValues(alpha: isDark ? 0.2 : 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                _typeIcon(),
                color: typeColor,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── اسم المنتج ──
                  Text(
                    productName,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  // ── كود المنتج ──
                  if (productCode != null)
                    Text(
                      productCode!,
                      style: TextStyle(
                        fontSize: 12,
                        color: secondaryTextColor,
                      ),
                    ),
                  const SizedBox(height: 2),
                  // ── اسم المخزن ──
                  Text(
                    warehouseName,
                    style: TextStyle(
                      fontSize: 12,
                      color: secondaryTextColor,
                    ),
                  ),
                ],
              ),
            ),
            // ── التفاصيل ──
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${quantity.toStringAsFixed(2)} ',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: typeColor,
                      ),
                    ),
                    Text(
                      UnitTranslator.translate(unit),
                      style: TextStyle(
                        fontSize: 12,
                        color: secondaryTextColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                // ── نوع الحركة (Badge) ──
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: typeColor.withValues(alpha: isDark ? 0.2 : 0.1),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    _typeLabel(),
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: typeColor,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                // ── التاريخ ──
                Text(
                  _formatDate(createdAt),
                  style: TextStyle(
                    fontSize: 10,
                    color: secondaryTextColor,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}