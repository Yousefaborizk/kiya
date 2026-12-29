import 'package:flutter_test/flutter_test.dart';
import 'package:si_exporter_os/core/utils/formatters.dart';
import 'package:si_exporter_os/core/utils/storage_files.dart';
import 'package:si_exporter_os/features/dashboard/dashboard_data.dart';

void main() {
  test('amounts are read with separators and Arabic digits', () {
    expect(parseAmount(' 1,250.50 '), 1250.5);
    expect(parseAmount('١٢٥٠٫٥'), 1250.5);
    expect(parseAmount(''), isNull);
    expect(parseAmount('12a'), isNull);
  });

  test('dashboard figures', () {
    final data = DashboardData({
      'finance': true,
      'sales_month': 120,
      'sales_previous': 100,
      'monthly': [
        {'month': '2026-11', 'sales': 100, 'revenue': 90, 'expenses': 10},
        {'month': '2026-12', 'sales': 120, 'revenue': 110, 'expenses': 150},
      ],
    });
    expect(data.salesChange, closeTo(0.2, 1e-9));
    expect(data.profitMonth, -40);
    expect(data.months.first.month, DateTime(2026, 11));
    expect(const DashboardData({'sales_month': 5}).salesChange, isNull);
  });

  test('path of a stored picture', () {
    const url = 'https://x.co/storage/v1/object/public/avatars/u1/9.png';
    expect(publicPath('avatars', url), 'u1/9.png');
    expect(publicPath('avatars', 'https://other.co/9.png'), isNull);
    expect(extensionOf('Scan.PDF'), 'pdf');
    expect(extensionOf('scan'), '');
  });
}
