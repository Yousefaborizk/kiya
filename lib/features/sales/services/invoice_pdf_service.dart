// lib/features/sales/services/invoice_pdf_service.dart

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:intl/intl.dart';
import '../models/invoice_model.dart';

class InvoicePdfService {
  static Future<void> generateAndPrint(
    InvoiceModel invoice, {
    required String companyName,
    List<String> companyLines = const [],
  }) async {
    // Cairo covers Arabic and Latin; the default PDF font has no Arabic at all.
    final font = await PdfGoogleFonts.cairoRegular();
    final fontBold = await PdfGoogleFonts.cairoBold();
    final pdf = pw.Document(
      theme: pw.ThemeData.withFont(base: font, bold: fontBold),
    );

    final dateFormat = DateFormat('yyyy-MM-dd');
    final invoiceDate = dateFormat.format(invoice.invoiceDate);
    final dueDate = invoice.dueDate != null
        ? dateFormat.format(invoice.dueDate!)
        : '-';

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (pw.Context context) {
          return [
            // ── Header ──
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      companyName,
                      textDirection: _directionOf(companyName),
                      style: pw.TextStyle(
                        fontSize: 24,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.blue900,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    for (final line in companyLines)
                      pw.Text(
                        line,
                        textDirection: _directionOf(line),
                        style: const pw.TextStyle(fontSize: 11),
                      ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'INVOICE',
                      style: pw.TextStyle(
                        fontSize: 20,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      'Number: ${invoice.invoiceNumber ?? "-"}',
                      style: pw.TextStyle(fontSize: 12),
                    ),
                    pw.Text(
                      'Date: $invoiceDate',
                      style: pw.TextStyle(fontSize: 12),
                    ),
                    if (invoice.dueDate != null)
                      pw.Text(
                        'Due Date: $dueDate',
                        style: pw.TextStyle(fontSize: 12),
                      ),
                  ],
                ),
              ],
            ),
            pw.Divider(thickness: 2, color: PdfColors.blue900),
            pw.SizedBox(height: 16),

            // ── Customer Info ──
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'Bill To:',
                      style: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      invoice.customerName ?? 'Walk-in Customer',
                      textDirection: _directionOf(invoice.customerName),
                      style: pw.TextStyle(fontSize: 14),
                    ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'Status:',
                      style: pw.TextStyle(
                        fontWeight: pw.FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      invoice.status.toUpperCase(),
                      style: pw.TextStyle(
                        fontSize: 14,
                        color: PdfColors.grey700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 24),

            // ── Items Table ──
            pw.TableHelper.fromTextArray(
              headers: ['#', 'Product', 'Details', 'Qty', 'Unit Price', 'Total'],
              data: (invoice.items ?? []).asMap().entries.map((entry) {
                final index = entry.key + 1;
                final item = entry.value;

                return [
                  index.toString(),
                  _cell(item.productName),
                  _cell(item.description),
                  item.quantity.toString(),
                  item.unitPrice.toStringAsFixed(2),
                  item.total.toStringAsFixed(2),
                ];
              }).toList(),
              headerStyle: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.blue900,
              ),
              cellAlignment: pw.Alignment.centerLeft,
              cellStyle: const pw.TextStyle(fontSize: 11),
              border: pw.TableBorder.all(
                color: PdfColors.grey300,
                width: 0.5,
              ),
              columnWidths: {
                0: const pw.FlexColumnWidth(1),
                1: const pw.FlexColumnWidth(3),
                2: const pw.FlexColumnWidth(4),
                3: const pw.FlexColumnWidth(1.5),
                4: const pw.FlexColumnWidth(2),
                5: const pw.FlexColumnWidth(2),
              },
            ),
            pw.SizedBox(height: 16),

            // ── Totals ──
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.Container(
                width: 250,
                child: pw.Column(
                  children: [
                    _buildTotalRow('Subtotal', invoice.subtotal),
                    _buildTotalRow(
                      'Discount',
                      -invoice.discount,
                      isDiscount: true,
                    ),
                    _buildTotalRow('Tax', invoice.tax),
                    pw.Divider(),
                    _buildTotalRow(
                      'Total',
                      invoice.total,
                      isBold: true,
                      color: PdfColors.blue900,
                    ),
                    _buildTotalRow('Paid', invoice.paidAmount),
                    _buildTotalRow(
                      'Remaining',
                      invoice.total - invoice.paidAmount,
                      isBold: true,
                    ),
                  ],
                ),
              ),
            ),
            pw.SizedBox(height: 40),

            // ── Footer ──
            pw.Divider(thickness: 0.5, color: PdfColors.grey400),
            pw.SizedBox(height: 8),
            pw.Center(
              child: pw.Text(
                'Thank you for choosing Kiya Lighting *^*',
                style: pw.TextStyle(
                  fontSize: 10,
                  color: PdfColors.grey600,
                ),
              ),
            ),
          ];
        },
      ),
    );

    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => pdf.save(),
      name: 'Invoice_${invoice.invoiceNumber ?? "Draft"}',
    );
  }

  static pw.TextDirection _directionOf(String? text) =>
      RegExp(r'[\u0600-\u06FF]').hasMatch(text ?? '')
          ? pw.TextDirection.rtl
          : pw.TextDirection.ltr;

  static pw.Widget _cell(String? text) {
    final value = (text == null || text.trim().isEmpty) ? '-' : text;
    return pw.Text(
      value,
      textDirection: _directionOf(value),
      style: const pw.TextStyle(fontSize: 11),
    );
  }

  static pw.Widget _buildTotalRow(
    String label,
    double amount, {
    bool isBold = false,
    bool isDiscount = false,
    PdfColor? color,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            label,
            style: pw.TextStyle(
              fontSize: isBold ? 14 : 12,
              fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
            ),
          ),
          pw.Text(
            '${isDiscount ? "-" : ""}${amount.abs().toStringAsFixed(2)} EGP',
            style: pw.TextStyle(
              fontSize: isBold ? 14 : 12,
              fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
              color: color ?? (isDiscount ? PdfColors.red700 : null),
            ),
          ),
        ],
      ),
    );
  }
}