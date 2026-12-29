import 'package:flutter_test/flutter_test.dart';
import 'package:si_exporter_os/core/utils/postgrest_utils.dart';
import 'package:si_exporter_os/features/reports/data/models/customer_statement_model.dart';
import 'package:si_exporter_os/features/reports/data/services/report_calculations.dart';
import 'package:si_exporter_os/utils/inventory_validators.dart';

void main() {
  test('days between dates ignores the time of day', () {
    expect(daysBetween(DateTime(2026, 1, 10), DateTime(2026, 1, 10, 23)), 0);
    expect(daysBetween(DateTime(2026, 1, 10, 23), DateTime(2026, 1, 11)), 1);
    expect(daysBetween(DateTime(2026, 1, 11), DateTime(2026, 1, 10)), -1);
  });

  test('statement balance equals what is left on the invoices', () {
    final lines = buildStatementLines([
      {
        'id': 'a',
        'invoice_number': 'INV-1',
        'invoice_date': '2026-01-10',
        'total': 100,
        'paid_amount': 70, // 50 by payment, 20 with no payment row
        'payments': [
          {'id': 'p', 'amount': 50, 'payment_date': '2026-02-01'},
        ],
      },
      {
        'id': 'b',
        'invoice_number': 'INV-2',
        'invoice_date': '2026-01-05',
        'total': 30,
        'paid_amount': 0,
        'payments': [],
      },
    ]);
    expect(lines.first.documentNumber, 'INV-2');
    expect(lines.last.type, StatementLineType.payment);
    final balance = lines.fold<double>(0, (s, l) => s + l.debit - l.credit);
    expect(balance, 60);
    // Opening balance on 1 February already counts the 20 paid in January.
    final opening = lines
        .where((l) => l.date.isBefore(DateTime(2026, 2)))
        .fold<double>(0, (s, l) => s + l.debit - l.credit);
    expect(opening, 110);
  });

  test('invoice discount is shared between its items', () {
    double share(double t) => invoiceDiscountShare(
        itemTotal: t, invoiceSubtotal: 100, invoiceDiscount: 10);
    expect(share(75) + share(25), 10);
    expect(
        invoiceDiscountShare(
            itemTotal: 0, invoiceSubtotal: 0, invoiceDiscount: 0),
        0);
  });

  test('search text cannot change the filter', () {
    expect(containsAnyFilter(['name', 'code'], 'ali'),
        'name.ilike."%ali%",code.ilike."%ali%"');
    expect(containsAnyFilter(['name'], 'a,id.not.is.null'),
        'name.ilike."%a,id.not.is.null%"');
    expect(containsAnyFilter(['name'], '5" 10%'),
        r'name.ilike."%5\" 10\\%%"');
  });

  test('all pages are read', () async {
    final data = List.generate(25, (i) => {'i': i});
    final rows = await fetchAllRows(
      (from, to) async =>
          data.sublist(from, to + 1 > data.length ? data.length : to + 1),
      pageSize: 10,
    );
    expect(rows.length, 25);
  });

  test('a stock count may be zero but not negative', () {
    expect(InventoryValidators.nonNegativeNumber('0'), isNull);
    expect(InventoryValidators.nonNegativeNumber('-1'), isNotNull);
    expect(InventoryValidators.positiveNumber('0'), isNotNull);
  });
}
