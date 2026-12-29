import 'package:intl/intl.dart' show NumberFormat;
import 'package:supabase_flutter/supabase_flutter.dart';

final _money = NumberFormat('#,##0.##', 'en');
final _compact = NumberFormat.compact(locale: 'en');

String formatMoney(num value, [String currency = 'EGP']) =>
    '${_money.format(value)} $currency';

String formatNumber(num value) => _money.format(value);

String formatCompact(num value) => _compact.format(value);

String formatDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String formatDateTime(DateTime d) {
  final l = d.toLocal();
  return '${formatDate(l)} ${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

/// Reads "1,250.5" and Arabic digits as well as plain numbers.
double? parseAmount(String text) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  final normal = text.trim().split('').map((c) {
    final i = arabic.indexOf(c);
    return i >= 0 ? '$i' : (c == '٫' ? '.' : c);
  }).join();
  return double.tryParse(normal.replaceAll(RegExp('[,٬]'), ''));
}

/// Translation key for an error, or null when its own text should be shown.
String? errorKey(Object error) {
  if (error is PostgrestException) {
    switch (error.code) {
      case '42501':
        return 'err_no_permission';
      case '23505':
        return 'err_duplicate';
      case '23503':
        return 'err_in_use';
      case 'PGRST202':
        return 'err_needs_update';
      case 'P0001':
        return null;
    }
  }
  if (error is StorageException) {
    if (error.statusCode == '404') return 'err_needs_update';
    if (error.statusCode == '403') return 'err_no_permission';
    if (error.statusCode == '413') return 'err_file_too_big';
    if (error.statusCode == '415') return 'err_file_type';
  }
  if (error.toString().contains('ClientException') ||
      error.toString().contains('SocketException')) {
    return 'err_connection';
  }
  return null;
}
