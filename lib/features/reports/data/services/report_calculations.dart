import '../models/customer_statement_model.dart';

double _num(dynamic v) => (v as num?)?.toDouble() ?? 0;

/// Whole days between two calendar dates, ignoring the time of day.
int daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day)
        .difference(DateTime.utc(from.year, from.month, from.day))
        .inDays;

/// Every movement on a customer's account, oldest first.
///
/// [invoices] are invoice rows with their `payments` embedded. An amount marked
/// as paid on the invoice without a payment row counts on the invoice date.
List<CustomerStatementLine> buildStatementLines(
  List<Map<String, dynamic>> invoices,
) {
  final lines = <CustomerStatementLine>[];
  for (final inv in invoices) {
    final id = inv['id'] as String;
    final number = inv['invoice_number'] as String? ?? '-';
    final date = DateTime.parse(inv['invoice_date'] as String);
    final total = _num(inv['total']);
    if (total > 0.001) {
      lines.add(CustomerStatementLine(
        date: date,
        type: StatementLineType.invoice,
        documentNumber: number,
        description: inv['notes'] as String?,
        debit: total,
        referenceId: id,
      ));
    }

    double paid = 0;
    for (final p in (inv['payments'] as List? ?? const [])) {
      final amount = _num(p['amount']);
      if (amount <= 0.001) continue;
      paid += amount;
      lines.add(CustomerStatementLine(
        date: DateTime.parse(p['payment_date'] as String),
        type: StatementLineType.payment,
        documentNumber: p['reference'] as String? ?? number,
        description: p['notes'] as String?,
        credit: amount,
        referenceId: p['id'] as String?,
      ));
    }

    final gap = _num(inv['paid_amount']) - paid;
    if (gap > 0.01) {
      lines.add(CustomerStatementLine(
        date: date,
        type: StatementLineType.payment,
        documentNumber: number,
        description: 'paid_at_creation',
        credit: gap,
        referenceId: id,
      ));
    }
  }

  lines.sort((a, b) {
    final c = a.date.compareTo(b.date);
    if (c != 0) return c;
    if (a.type != b.type) {
      return a.type == StatementLineType.invoice ? -1 : 1;
    }
    return a.documentNumber.compareTo(b.documentNumber);
  });
  return lines;
}

/// An item's share of the discount given on the whole invoice.
double invoiceDiscountShare({
  required double itemTotal,
  required double invoiceSubtotal,
  required double invoiceDiscount,
}) =>
    invoiceSubtotal <= 0 ? 0 : invoiceDiscount * itemTotal / invoiceSubtotal;
