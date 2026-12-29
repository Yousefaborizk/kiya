import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/utils/postgrest_utils.dart';
import '../../../sales/models/customer_model.dart';
import '../models/ar_aging_model.dart';
import '../models/customer_statement_model.dart';
import '../models/invoice_register_model.dart';
import '../models/low_stock_model.dart';
import '../models/sales_by_customer_model.dart';
import '../models/sales_by_product_model.dart';
import '../models/stock_movement_model.dart';
import '../models/stock_valuation_model.dart';
import 'report_calculations.dart';

class ReportsService {
  final SupabaseClient _client = Supabase.instance.client;

  /// الفواتير اللي بتتحسب في التقارير: المسودة والملغية برة.
  static const _countedStatuses = ['issued', 'paid', 'partially_paid'];

  // ============================================
  // CUSTOMER STATEMENT
  // ============================================
  Future<CustomerStatementModel> getCustomerStatement({
    required String customerId,
    required DateTime fromDate,
    required DateTime toDate,
  }) async {
    try {
      final customerData = await _client
          .from('customers')
          .select()
          .eq('id', customerId)
          .single();
      final customer = CustomerModel.fromJson(customerData);

      final invoices = await fetchAllRows((from, to) => _client
          .from('invoices')
          .select(
            'id, invoice_number, invoice_date, total, paid_amount, notes, '
            'payments(id, amount, payment_date, reference, notes)',
          )
          .eq('customer_id', customerId)
          .inFilter('status', _countedStatuses)
          .order('invoice_date')
          .order('id')
          .range(from, to));

      double openingBalance = 0;
      final rawLines = <CustomerStatementLine>[];
      for (final line in buildStatementLines(invoices)) {
        if (daysBetween(line.date, fromDate) > 0) {
          openingBalance += line.debit - line.credit;
        } else if (daysBetween(line.date, toDate) >= 0) {
          rawLines.add(line);
        }
      }

      double running = openingBalance;
      final lines = <CustomerStatementLine>[];
      double totalDebits = 0;
      double totalCredits = 0;
      for (final l in rawLines) {
        running += l.debit - l.credit;
        totalDebits += l.debit;
        totalCredits += l.credit;
        lines.add(CustomerStatementLine(
          date: l.date,
          type: l.type,
          documentNumber: l.documentNumber,
          description: l.description,
          debit: l.debit,
          credit: l.credit,
          runningBalance: running,
          referenceId: l.referenceId,
        ));
      }

      return CustomerStatementModel(
        customer: customer,
        fromDate: fromDate,
        toDate: toDate,
        openingBalance: openingBalance,
        totalDebits: totalDebits,
        totalCredits: totalCredits,
        closingBalance: running,
        invoiceCount: rawLines
            .where((l) => l.type == StatementLineType.invoice)
            .length,
        paymentCount: rawLines
            .where((l) => l.type == StatementLineType.payment)
            .length,
        lines: lines,
      );
    } on PostgrestException catch (e) {
      debugPrint('CUSTOMER STATEMENT PG ERROR: ${e.code} - ${e.message}');
      throw Exception(e.message);
    } catch (e) {
      debugPrint('CUSTOMER STATEMENT ERROR: $e');
      rethrow;
    }
  }

  // ============================================
  // AR AGING
  // ============================================
  Future<ArAgingModel> getArAging({
    required DateTime asOfDate,
    String? customerId,
  }) async {
    try {
      final asOfStr = _fmt(asOfDate);

      var invQuery = _client
          .from('invoices')
          .select(
            'id, invoice_number, invoice_date, due_date, total, paid_amount, '
            'customer_id, customers(id, customer_code, name, phone), '
            'payments(amount, payment_date)',
          )
          .inFilter('status', _countedStatuses)
          .lte('invoice_date', asOfStr);

      if (customerId != null) {
        invQuery = invQuery.eq('customer_id', customerId);
      }

      final invoices = await fetchAllRows((from, to) =>
          invQuery.order('invoice_date').order('id').range(from, to));

      final Map<String, _ArAgingAccumulator> acc = {};

      for (final inv in invoices) {
        final total = (inv['total'] as num?)?.toDouble() ?? 0;
        if (total <= 0.001) continue;

        final paidOnInvoice = (inv['paid_amount'] as num?)?.toDouble() ?? 0;
        double paidViaPaymentsAll = 0;
        double paidViaPaymentsAsOf = 0;
        for (final p in (inv['payments'] as List? ?? const [])) {
          final amount = (p['amount'] as num?)?.toDouble() ?? 0;
          paidViaPaymentsAll += amount;
          final paidOn = DateTime.parse(p['payment_date'] as String);
          if (daysBetween(paidOn, asOfDate) >= 0) paidViaPaymentsAsOf += amount;
        }

        final implicitGap =
            (paidOnInvoice - paidViaPaymentsAll).clamp(0.0, double.infinity);

        final paidAsOf = paidViaPaymentsAsOf + implicitGap;
        final outstanding = (total - paidAsOf).clamp(0.0, double.infinity);

        if (outstanding <= 0.001) continue;

        final dueStr = inv['due_date'] as String?;
        final refDate = dueStr != null
            ? DateTime.parse(dueStr)
            : DateTime.parse(inv['invoice_date'] as String);

        final daysOverdue = daysBetween(refDate, asOfDate);

        final cust = inv['customers'] as Map<String, dynamic>?;
        if (cust == null) continue;
        final custId = cust['id'] as String;

        final accEntry = acc.putIfAbsent(
          custId,
          () => _ArAgingAccumulator(
            customerId: custId,
            customerCode: cust['customer_code'] as String?,
            customerName: cust['name'] as String,
            phone: cust['phone'] as String?,
          ),
        );
        accEntry.addInvoice(outstanding, daysOverdue, refDate);
      }

      final rows = acc.values.map((a) => a.build()).toList()
        ..sort((a, b) => b.totalOutstanding.compareTo(a.totalOutstanding));

      return ArAgingModel.fromRows(asOfDate, rows);
    } on PostgrestException catch (e) {
      debugPrint('AR AGING PG ERROR: ${e.code} - ${e.message}');
      throw Exception(e.message);
    } catch (e) {
      debugPrint('AR AGING ERROR: $e');
      rethrow;
    }
  }

  // ============================================
  // SALES BY PRODUCT
  // ============================================
  Future<SalesByProductModel> getSalesByProduct({
    required DateTime fromDate,
    required DateTime toDate,
    String? categoryId,
  }) async {
    try {
      final fromStr = _fmt(fromDate);
      final toStr = _fmt(toDate);

      final itemsData = await fetchAllRows((from, to) => _client
          .from('invoice_items')
          .select(
            'id, invoice_id, product_id, quantity, unit_price, discount, total, '
            'invoices!inner(status, invoice_date, subtotal, discount), '
            'products(id, name, product_code, unit, category_id)',
          )
          .inFilter('invoices.status', _countedStatuses)
          .gte('invoices.invoice_date', fromStr)
          .lte('invoices.invoice_date', toStr)
          .order('id')
          .range(from, to));

      final Map<String, _SalesProductAcc> acc = {};

      for (final item in itemsData) {
        final productData = item['products'] as Map<String, dynamic>?;
        if (productData == null) continue;

        if (categoryId != null && productData['category_id'] != categoryId) {
          continue;
        }

        final productId = productData['id'] as String;
        final invoiceId = item['invoice_id'] as String;
        final qty = (item['quantity'] as num?)?.toDouble() ?? 0;
        final unitPrice = (item['unit_price'] as num?)?.toDouble() ?? 0;
        final discount = (item['discount'] as num?)?.toDouble() ?? 0;
        final total = (item['total'] as num?)?.toDouble() ?? 0;
        final gross = unitPrice * qty;

        // خصم الفاتورة بيتوزع على الأصناف بنسبة قيمتها
        final inv = item['invoices'] as Map<String, dynamic>;
        final share = invoiceDiscountShare(
          itemTotal: total,
          invoiceSubtotal: (inv['subtotal'] as num?)?.toDouble() ?? 0,
          invoiceDiscount: (inv['discount'] as num?)?.toDouble() ?? 0,
        );

        final entry = acc.putIfAbsent(
          productId,
          () => _SalesProductAcc(
            productId: productId,
            productCode: productData['product_code'] as String? ?? '-',
            productName: productData['name'] as String? ?? '-',
            unit: productData['unit'] as String? ?? 'قطعة',
          ),
        );
        entry.addItem(
          invoiceId,
          qty,
          gross,
          discount + share,
          total - share,
        );
      }

      final rows = acc.values.map((e) => e.build()).toList();
      return SalesByProductModel.fromRows(fromDate, toDate, rows);
    } on PostgrestException catch (e) {
      debugPrint('SALES BY PRODUCT PG ERROR: ${e.code} - ${e.message}');
      throw Exception(e.message);
    } catch (e) {
      debugPrint('SALES BY PRODUCT ERROR: $e');
      rethrow;
    }
  }

  // ============================================
  // SALES BY CUSTOMER
  // ============================================
  Future<SalesByCustomerModel> getSalesByCustomer({
    required DateTime fromDate,
    required DateTime toDate,
    String? customerId,
  }) async {
    try {
      final fromStr = _fmt(fromDate);
      final toStr = _fmt(toDate);

      var invQuery = _client
          .from('invoices')
          .select(
            'id, customer_id, subtotal, discount, total, '
            'customers(id, customer_code, name, phone)',
          )
          .inFilter('status', _countedStatuses)
          .gte('invoice_date', fromStr)
          .lte('invoice_date', toStr);

      if (customerId != null) {
        invQuery = invQuery.eq('customer_id', customerId);
      }

      final invoicesData = await fetchAllRows(
          (from, to) => invQuery.order('id').range(from, to));

      if (invoicesData.isEmpty) {
        return SalesByCustomerModel.fromRows(fromDate, toDate, const []);
      }

      final Map<String, _SalesCustomerAcc> acc = {};

      for (final inv in invoicesData) {
        final custData = inv['customers'] as Map<String, dynamic>?;
        if (custData == null) continue;

        final custId = custData['id'] as String;
        final subtotal = (inv['subtotal'] as num?)?.toDouble() ?? 0;
        final discount = (inv['discount'] as num?)?.toDouble() ?? 0;
        final total = (inv['total'] as num?)?.toDouble() ?? 0;

        final entry = acc.putIfAbsent(
          custId,
          () => _SalesCustomerAcc(
            customerId: custId,
            customerCode: custData['customer_code'] as String?,
            customerName: custData['name'] as String? ?? '-',
            phone: custData['phone'] as String?,
          ),
        );
        entry.addInvoice(subtotal, discount, total);
      }

      final rows = acc.values.map((e) => e.build()).toList();
      return SalesByCustomerModel.fromRows(fromDate, toDate, rows);
    } on PostgrestException catch (e) {
      debugPrint('SALES BY CUSTOMER PG ERROR: ${e.code} - ${e.message}');
      throw Exception(e.message);
    } catch (e) {
      debugPrint('SALES BY CUSTOMER ERROR: $e');
      rethrow;
    }
  }

  // ============================================
  // LOW STOCK
  // ============================================
  Future<LowStockModel> getLowStock({
    DateTime? asOfDate,
    String? categoryId,
  }) async {
    try {
      final now = asOfDate ?? DateTime.now();

      var prodQuery = _client
          .from('products')
          .select('id, name, product_code, unit, min_stock_level, category_id, '
              'inventory_stock(quantity, last_updated_at)')
          .eq('is_active', true)
          .gt('min_stock_level', 0);

      if (categoryId != null) {
        prodQuery = prodQuery.eq('category_id', categoryId);
      }

      final products = await fetchAllRows(
          (from, to) => prodQuery.order('id').range(from, to));

      if (products.isEmpty) {
        return LowStockModel.fromRows(now, const []);
      }

      final Map<String, double> totalQty = {};
      final Map<String, DateTime> lastUpdated = {};

      for (final (pid, s) in products.expand((p) =>
          (p['inventory_stock'] as List? ?? const [])
              .map((s) => (p['id'] as String, s as Map<String, dynamic>)))) {
        final qty = (s['quantity'] as num?)?.toDouble() ?? 0;
        totalQty[pid] = (totalQty[pid] ?? 0) + qty;

        final updatedAt = s['last_updated_at'] != null
            ? DateTime.parse(s['last_updated_at'] as String)
            : null;
        if (updatedAt != null) {
          final existing = lastUpdated[pid];
          if (existing == null || updatedAt.isAfter(existing)) {
            lastUpdated[pid] = updatedAt;
          }
        }
      }

      final rows = <LowStockRow>[];
      for (final p in products) {
        final pid = p['id'] as String;
        final minLevel = (p['min_stock_level'] as num?)?.toInt() ?? 0;
        if (minLevel <= 0) continue;

        final current = totalQty[pid] ?? 0;

        if (current >= minLevel) continue;

        final shortfall = minLevel - current;

        LowStockSeverity severity;
        if (current.abs() < 0.001) {
          severity = LowStockSeverity.outOfStock;
        } else if (current < minLevel * 0.5) {
          severity = LowStockSeverity.critical;
        } else {
          severity = LowStockSeverity.low;
        }

        rows.add(LowStockRow(
          productId: pid,
          productCode: p['product_code'] as String? ?? '-',
          productName: p['name'] as String? ?? '-',
          unit: p['unit'] as String? ?? 'قطعة',
          currentStock: current,
          minStockLevel: minLevel,
          shortfall: shortfall,
          severity: severity,
          lastUpdatedAt: lastUpdated[pid],
        ));
      }

      return LowStockModel.fromRows(now, rows);
    } on PostgrestException catch (e) {
      debugPrint('LOW STOCK PG ERROR: ${e.code} - ${e.message}');
      throw Exception(e.message);
    } catch (e) {
      debugPrint('LOW STOCK ERROR: $e');
      rethrow;
    }
  }

  // ============================================
  // STOCK VALUATION
  // ============================================
  Future<StockValuationModel> getStockValuation({
    DateTime? asOfDate,
    String? warehouseId,
    String? categoryId,
    bool includeZeroStock = false,
  }) async {
    try {
      final now = asOfDate ?? DateTime.now();

      var stockQuery = _client.from('inventory_stock').select(
            'product_id, warehouse_id, quantity, last_updated_at, '
            'products(id, name, product_code, unit, purchase_price, '
            'selling_price, category_id, is_active), '
            'warehouses(id, name, is_active)',
          );

      if (warehouseId != null) {
        stockQuery = stockQuery.eq('warehouse_id', warehouseId);
      }

      final stockList = await fetchAllRows(
          (from, to) => stockQuery.order('id').range(from, to));

      if (stockList.isEmpty) {
        return StockValuationModel.fromRows(now, const []);
      }

      final rows = <StockValuationRow>[];

      for (final s in stockList) {
        final productData = s['products'] as Map<String, dynamic>?;
        final warehouseData = s['warehouses'] as Map<String, dynamic>?;
        if (productData == null || warehouseData == null) continue;

        final isActive = productData['is_active'] as bool? ?? true;
        if (!isActive) continue;

        if (categoryId != null && productData['category_id'] != categoryId) {
          continue;
        }

        final whActive = warehouseData['is_active'] as bool? ?? true;
        if (!whActive) continue;

        final qty = (s['quantity'] as num?)?.toDouble() ?? 0;

        if (!includeZeroStock && qty.abs() < 0.001) continue;

        final purchasePrice =
            (productData['purchase_price'] as num?)?.toDouble() ?? 0;
        final sellingPrice =
            (productData['selling_price'] as num?)?.toDouble() ?? 0;

        rows.add(StockValuationRow(
          productId: productData['id'] as String,
          productCode: productData['product_code'] as String? ?? '-',
          productName: productData['name'] as String? ?? '-',
          unit: productData['unit'] as String? ?? 'قطعة',
          warehouseId: warehouseData['id'] as String,
          warehouseName: warehouseData['name'] as String? ?? '-',
          quantity: qty,
          purchasePrice: purchasePrice,
          sellingPrice: sellingPrice,
        ));
      }

      return StockValuationModel.fromRows(now, rows);
    } on PostgrestException catch (e) {
      debugPrint('STOCK VALUATION PG ERROR: ${e.code} - ${e.message}');
      throw Exception(e.message);
    } catch (e) {
      debugPrint('STOCK VALUATION ERROR: $e');
      rethrow;
    }
  }

  // ============================================
  // STOCK MOVEMENT
  // ============================================
  Future<StockMovementModel> getStockMovement({
    required DateTime fromDate,
    required DateTime toDate,
    String? warehouseId,
    String? productId,
    StockMovementType? type,
  }) async {
    try {
      // created_at متخزن بتوقيت UTC، فبنحوّل بداية ونهاية اليوم المحلي
      final fromStr = DateTime(fromDate.year, fromDate.month, fromDate.day)
          .toUtc()
          .toIso8601String();
      final toStr = DateTime(toDate.year, toDate.month, toDate.day + 1)
          .toUtc()
          .toIso8601String();

      var query = _client
          .from('inventory_transactions')
          .select(
            'id, product_id, warehouse_id, transaction_type, quantity, '
            'unit_price, reference_type, notes, created_at, '
            'products(id, name, product_code, unit), '
            'warehouses(id, name)',
          )
          .gte('created_at', fromStr)
          .lt('created_at', toStr);

      if (warehouseId != null) query = query.eq('warehouse_id', warehouseId);
      if (productId != null) query = query.eq('product_id', productId);
      if (type != null) query = query.eq('transaction_type', type.dbValue);

      final data = await fetchAllRows((from, to) => query
          .order('created_at', ascending: false)
          .order('id')
          .range(from, to));

      final rows = <StockMovementRow>[];
      for (final t in data) {
        final productData = t['products'] as Map<String, dynamic>?;
        final warehouseData = t['warehouses'] as Map<String, dynamic>?;
        if (productData == null || warehouseData == null) continue;

        final qty = (t['quantity'] as num?)?.toDouble() ?? 0;
        final unitPrice = (t['unit_price'] as num?)?.toDouble() ?? 0;

        rows.add(StockMovementRow(
          id: t['id'] as String,
          date: DateTime.parse(t['created_at'] as String).toLocal(),
          productId: productData['id'] as String,
          productCode: productData['product_code'] as String? ?? '-',
          productName: productData['name'] as String? ?? '-',
          unit: productData['unit'] as String? ?? 'قطعة',
          warehouseId: warehouseData['id'] as String,
          warehouseName: warehouseData['name'] as String? ?? '-',
          type: StockMovementTypeX.fromDb(t['transaction_type'] as String),
          quantity: qty,
          unitPrice: unitPrice,
          totalValue: qty * unitPrice,
          referenceType: t['reference_type'] as String?,
          notes: t['notes'] as String?,
        ));
      }

      return StockMovementModel.fromRows(fromDate, toDate, rows);
    } on PostgrestException catch (e) {
      debugPrint('STOCK MOVEMENT PG ERROR: ${e.code} - ${e.message}');
      throw Exception(e.message);
    } catch (e) {
      debugPrint('STOCK MOVEMENT ERROR: $e');
      rethrow;
    }
  }

  // ============================================
  // INVOICE REGISTER
  // ============================================
  Future<InvoiceRegisterModel> getInvoiceRegister({
    required DateTime fromDate,
    required DateTime toDate,
    InvoiceRegisterStatus? status,
  }) async {
    try {
      final fromStr = _fmt(fromDate);
      final toStr = _fmt(toDate);

      var query = _client
          .from('invoices')
          .select(
            'id, invoice_number, invoice_date, due_date, status, '
            'subtotal, discount, tax, total, paid_amount, '
            'customer_id, customers(id, customer_code, name)',
          )
          .gte('invoice_date', fromStr)
          .lte('invoice_date', toStr);

      if (status != null && status != InvoiceRegisterStatus.all) {
        query = query.eq('status', status.dbValue);
      }

      final data = await fetchAllRows((from, to) => query
          .order('invoice_date', ascending: false)
          .order('id')
          .range(from, to));

      final rows = <InvoiceRegisterRow>[];
      for (final inv in data) {
        final custData = inv['customers'] as Map<String, dynamic>?;

        rows.add(InvoiceRegisterRow(
          id: inv['id'] as String,
          invoiceNumber: inv['invoice_number'] as String? ?? '-',
          invoiceDate: DateTime.parse(inv['invoice_date'] as String),
          dueDate: inv['due_date'] != null
              ? DateTime.parse(inv['due_date'] as String)
              : null,
          customerId: custData?['id'] as String?,
          customerCode: custData?['customer_code'] as String?,
          customerName: custData?['name'] as String?,
          status: inv['status'] as String? ?? 'draft',
          subtotal: (inv['subtotal'] as num?)?.toDouble() ?? 0,
          discount: (inv['discount'] as num?)?.toDouble() ?? 0,
          tax: (inv['tax'] as num?)?.toDouble() ?? 0,
          total: (inv['total'] as num?)?.toDouble() ?? 0,
          paidAmount: (inv['paid_amount'] as num?)?.toDouble() ?? 0,
        ));
      }

      return InvoiceRegisterModel.fromRows(fromDate, toDate, rows);
    } on PostgrestException catch (e) {
      debugPrint('INVOICE REGISTER PG ERROR: ${e.code} - ${e.message}');
      throw Exception(e.message);
    } catch (e) {
      debugPrint('INVOICE REGISTER ERROR: $e');
      rethrow;
    }
  }

  // ============================================
  // HELPERS
  // ============================================
  String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

// ============================================
// Accumulators (internal)
// ============================================
class _ArAgingAccumulator {
  final String customerId;
  final String? customerCode;
  final String customerName;
  final String? phone;

  double current = 0;
  double days1To30 = 0;
  double days31To60 = 0;
  double days61To90 = 0;
  double over90 = 0;
  int invoiceCount = 0;
  DateTime? oldestDueDate;

  _ArAgingAccumulator({
    required this.customerId,
    this.customerCode,
    required this.customerName,
    this.phone,
  });

  void addInvoice(double outstanding, int daysOverdue, DateTime refDate) {
    invoiceCount++;
    if (oldestDueDate == null || refDate.isBefore(oldestDueDate!)) {
      oldestDueDate = refDate;
    }

    // المستحق النهاردة لسه مش متأخر
    if (daysOverdue <= 0) {
      current += outstanding;
    } else if (daysOverdue <= 30) {
      days1To30 += outstanding;
    } else if (daysOverdue <= 60) {
      days31To60 += outstanding;
    } else if (daysOverdue <= 90) {
      days61To90 += outstanding;
    } else {
      over90 += outstanding;
    }
  }

  ArAgingCustomerRow build() => ArAgingCustomerRow(
        customerId: customerId,
        customerCode: customerCode,
        customerName: customerName,
        phone: phone,
        current: current,
        days1To30: days1To30,
        days31To60: days31To60,
        days61To90: days61To90,
        over90: over90,
        invoiceCount: invoiceCount,
        oldestDueDate: oldestDueDate,
      );
}

class _SalesProductAcc {
  final String productId;
  final String productCode;
  final String productName;
  final String unit;

  double quantitySold = 0;
  double grossAmount = 0;
  double discountAmount = 0;
  double netAmount = 0;
  final Set<String> _invoiceIds = {};

  _SalesProductAcc({
    required this.productId,
    required this.productCode,
    required this.productName,
    required this.unit,
  });

  void addItem(
    String invoiceId,
    double qty,
    double gross,
    double discount,
    double net,
  ) {
    quantitySold += qty;
    grossAmount += gross;
    discountAmount += discount;
    netAmount += net;
    _invoiceIds.add(invoiceId);
  }

  SalesByProductRow build() => SalesByProductRow(
        productId: productId,
        productCode: productCode,
        productName: productName,
        unit: unit,
        quantitySold: quantitySold,
        grossAmount: grossAmount,
        discountAmount: discountAmount,
        netAmount: netAmount,
        invoiceCount: _invoiceIds.length,
      );
}

class _SalesCustomerAcc {
  final String customerId;
  final String? customerCode;
  final String customerName;
  final String? phone;

  int invoiceCount = 0;
  double grossAmount = 0;
  double discountAmount = 0;
  double netAmount = 0;

  _SalesCustomerAcc({
    required this.customerId,
    this.customerCode,
    required this.customerName,
    this.phone,
  });

  void addInvoice(double gross, double discount, double net) {
    invoiceCount++;
    grossAmount += gross;
    discountAmount += discount;
    netAmount += net;
  }

  SalesByCustomerRow build() => SalesByCustomerRow(
        customerId: customerId,
        customerCode: customerCode,
        customerName: customerName,
        phone: phone,
        invoiceCount: invoiceCount,
        grossAmount: grossAmount,
        discountAmount: discountAmount,
        netAmount: netAmount,
      );
}
