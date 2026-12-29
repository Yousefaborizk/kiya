import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/postgrest_utils.dart';
import '../../models/customer_model.dart';
import '../../models/invoice_item_model.dart';
import '../../models/invoice_model.dart';
import '../../models/payment_model.dart';

class SalesService {
  final SupabaseClient _client = Supabase.instance.client;

  // ============================================
  // CUSTOMERS
  // ============================================
  /// All matching customers, or only rows [from] to [to] for a list that pages.
  Future<List<CustomerModel>> getCustomers({
    String? search,
    int? from,
    int? to,
  }) async {
    var query = _client.from(AppConstants.tableCustomers).select();
    if (search != null && search.trim().isNotEmpty) {
      query = query.or(containsAnyFilter(
        ['name', 'customer_code', 'phone', 'email', 'legal_name'],
        search,
      ));
    }
    Future<List<Map<String, dynamic>>> page(int from, int to) => query
        .order('created_at', ascending: false)
        .order('id')
        .range(from, to);
    final data = from != null && to != null
        ? await page(from, to)
        : await fetchAllRows(page);
    return data.map(CustomerModel.fromJson).toList();
  }

  Future<CustomerModel?> getCustomerById(String id) async {
    final data = await _client
        .from(AppConstants.tableCustomers)
        .select()
        .eq('id', id)
        .maybeSingle();
    if (data == null) return null;
    return CustomerModel.fromJson(data);
  }

  Future<CustomerModel> createCustomer(CustomerModel customer) async {
    try {
      final payload = customer.toJson();
      final data = await _client
          .from(AppConstants.tableCustomers)
          .insert(payload)
          .select()
          .single();
      return CustomerModel.fromJson(data);
    } catch (e) {
      debugPrint('CREATE CUSTOMER ERROR: $e');
      rethrow;
    }
  }

  Future<CustomerModel> updateCustomer(String id, Map<String, dynamic> updates) async {
    final data = await _client
        .from(AppConstants.tableCustomers)
        .update(updates)
        .eq('id', id)
        .select()
        .single();
    return CustomerModel.fromJson(data);
  }

  Future<void> deleteCustomer(String id) async {
    await _client
        .from(AppConstants.tableCustomers)
        .update({'is_active': false}).eq('id', id);
  }

  // ============================================
  // INVOICES
  // ============================================
  Future<List<InvoiceModel>> getInvoices({
    String? status,
    String? search,
    required int from,
    required int to,
  }) async {
    var query =
        _client.from(AppConstants.tableInvoices).select('*, customers(name)');
    if (status != null) query = query.eq('status', status);
    if (search != null && search.trim().isNotEmpty) {
      // An invoice is looked for by its number or by its customer.
      final customers = await _client
          .from(AppConstants.tableCustomers)
          .select('id')
          .or(containsAnyFilter(['name'], search))
          .limit(100);
      final ids = customers.map((c) => c['id']).join(',');
      query = query.or([
        containsAnyFilter(['invoice_number'], search),
        if (ids.isNotEmpty) 'customer_id.in.($ids)',
      ].join(','));
    }
    final data = await query
        .order('created_at', ascending: false)
        .order('id')
        .range(from, to);
    return data.map(InvoiceModel.fromJson).toList();
  }

  Future<InvoiceModel?> getInvoiceById(String id) async {
    // 👇 التعديل هنا: بنجيب بيانات المنتج (name, description) وبيانات المخزن
    final data = await _client
        .from(AppConstants.tableInvoices)
        .select('''
          *, 
          customers(name), 
          invoice_items(
            *, 
            products(name, description), 
            warehouses(name)
          )
        ''')
        .eq('id', id)
        .maybeSingle();
        
    if (data == null) return null;
    return InvoiceModel.fromJson(data);
  }

  /// يرجّع الـ id بتاع الفاتورة الجديدة.
  Future<String> createInvoice(
    InvoiceModel invoice,
    List<InvoiceItemModel> items,
  ) async {
    try {
      final invoicePayload = invoice.toJson();

      final itemsPayload = items
          .map((item) => {
                'product_id': item.productId,
                'warehouse_id': item.warehouseId,
                'quantity': item.quantity,
                'unit_price': item.unitPrice,
                'discount': item.discount,
                'total': item.total,
                'description': item.description, // 👈 بنبعت الوصف
              })
          .toList();

      final id = await _client.rpc('create_invoice_with_items', params: {
        'p_invoice': invoicePayload,
        'p_items': itemsPayload,
      });

      debugPrint('INVOICE CREATED SUCCESSFULLY');
      return id as String;
    } on PostgrestException catch (e) {
      debugPrint('POSTGRES ERROR CODE: ${e.code}');
      debugPrint('POSTGRES ERROR MESSAGE: ${e.message}');

      if (e.code == 'P0001' || e.message.contains('الكمية غير كافية')) {
        throw Exception(e.message);
      }
      if (e.code == '23505') {
        if (e.message.contains('invoice_number')) {
          throw Exception('رقم الفاتورة مستخدم بالفعل. أعد المحاولة.');
        }
        throw Exception('بيانات مكررة: ${e.details ?? e.message}');
      }
      if (e.code == '23503') {
        throw Exception('مرجع غير موجود (منتج أو مخزن أو عميل).');
      }
      if (e.code == '23502') {
        throw Exception('حقل مطلوب ناقص: ${e.details ?? e.message}');
      }
      if (e.code == '42883') {
        throw Exception('دالة create_invoice_with_items غير موجودة. راجع إعدادات الداتابيز.');
      }
      throw Exception(e.message);
    } catch (e) {
      debugPrint('CREATE INVOICE ERROR: $e');
      rethrow;
    }
  }

  /// إلغاء فاتورة غير مدفوعة: المخزون بيرجع والقيد المحاسبي بيتلغي معاها.
  Future<void> cancelInvoice(String id) async {
    try {
      await _client.rpc('cancel_invoice_with_stock', params: {
        'p_invoice_id': id,
      });
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    }
  }

  // ============================================
  // PAYMENTS
  // ============================================
  Future<List<PaymentModel>> getPayments(String invoiceId) async {
    final data = await _client
        .from(AppConstants.tablePayments)
        .select()
        .eq('invoice_id', invoiceId)
        .order('payment_date', ascending: false);
    return (data as List)
        .map((e) => PaymentModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> createPayment(PaymentModel payment) async {
    if (payment.amount <= 0) throw Exception('قيمة الدفعة يجب أن تكون أكبر من صفر');
    try {
      await _client.rpc('create_payment_atomic', params: {
        'p_invoice_id': payment.invoiceId,
        'p_amount': payment.amount,
        'p_payment_method': payment.paymentMethod,
        'p_reference': payment.reference,
        'p_notes': payment.notes,
      });
      debugPrint('PAYMENT CREATED SUCCESSFULLY');
    } on PostgrestException catch (e) {
      throw Exception(e.message);
    } catch (e) {
      rethrow;
    }
  }
}