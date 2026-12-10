import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../utils/unit_translator.dart';

class StockCard extends StatelessWidget {
  final String productName;
  final String? productCode;
  final String warehouseName;
  final double quantity;
  final String unit;

  const StockCard({
    super.key,
    required this.productName,
    this.productCode,
    required this.warehouseName,
    required this.quantity,
    this.unit = 'قطعة',
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    // 👇 تحديد لون الكمية (أخضر/برتقالي/أحمر) بشكل واضح
    Color qtyColor;
    if (quantity <= 0) {
      qtyColor = AppColors.error;
    } else if (quantity < 10) {
      qtyColor = AppColors.warning;
    } else {
      qtyColor = AppColors.success;
    }

    // 👇 لون النصوص الثانوية (يستخدم onSurface مع شفافية مناسبة)
    final secondaryTextColor = theme.colorScheme.onSurface.withValues(alpha: 0.6);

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
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: qtyColor.withValues(alpha: isDark ? 0.2 : 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.inventory_2_outlined,
                color: qtyColor,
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
                      color: theme.colorScheme.onSurface, // 👈 لون النص الأساسي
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
            // ── الكمية ──
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  quantity.toStringAsFixed(2),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: qtyColor,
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
          ],
        ),
      ),
    );
  }
}