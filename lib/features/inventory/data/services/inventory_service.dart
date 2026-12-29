// lib/features/inventory/data/services/inventory_service.dart

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/postgrest_utils.dart';
import '../../models/inventory_stock_model.dart';
import '../../models/inventory_transaction_model.dart';
import '../../models/warehouse_model.dart';

class InventoryService {
  final SupabaseClient _client = Supabase.instance.client;

  // ============================================
  // WAREHOUSES
  // ============================================
  Future<List<WarehouseModel>> getWarehouses() async {
    try {
      final data = await _client
          .from(AppConstants.tableWarehouses)
          .select()
          .eq('is_active', true)
          .order('name', ascending: true);

      debugPrint('GET WAREHOUSES: ${data.length} rows');
      return (data as List)
          .map((e) => WarehouseModel.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('GET WAREHOUSES ERROR: $e');
      rethrow;
    }
  }

  Future<WarehouseModel> createWarehouse(WarehouseModel warehouse) async {
    try {
      final payload = warehouse.toJson();
      debugPrint('INSERT WAREHOUSE PAYLOAD: $payload');
      await _client.from(AppConstants.tableWarehouses).insert(payload);
      return warehouse;
    } catch (e) {
      debugPrint('CREATE WAREHOUSE ERROR: $e');
      rethrow;
    }
  }

  Future<void> updateWarehouse(
    String id,
    Map<String, dynamic> updates,
  ) async {
    await _client
        .from(AppConstants.tableWarehouses)
        .update(updates)
        .eq('id', id);
  }

  Future<void> deleteWarehouse(String id) async {
    await _client
        .from(AppConstants.tableWarehouses)
        .update({'is_active': false}).eq('id', id);
  }

  // ============================================
  // INVENTORY STOCK
  // ============================================
  Future<List<InventoryStockModel>> getStock({
    String? warehouseId,
    String? productId,
    String? search,
  }) async {
    try {
      var query = _client
          .from(AppConstants.tableInventoryStock)
          .select('*, products!inner(name, product_code)');

      if (warehouseId != null) query = query.eq('warehouse_id', warehouseId);
      if (productId != null) query = query.eq('product_id', productId);
      if (search != null && search.trim().isNotEmpty) {
        query = query.or(
          containsAnyFilter(['name', 'product_code'], search),
          referencedTable: 'products',
        );
      }

      final data = await fetchAllRows((from, to) => query
          .order('last_updated_at', ascending: false)
          .order('id')
          .range(from, to));
      debugPrint('GET STOCK: ${data.length} rows');

      return data.map(InventoryStockModel.fromJson).toList();
    } catch (e) {
      debugPrint('GET STOCK ERROR: $e');
      rethrow;
    }
  }

  Future<InventoryStockModel?> getStockByProductAndWarehouse(
    String productId,
    String warehouseId,
  ) async {
    final data = await _client
        .from(AppConstants.tableInventoryStock)
        .select()
        .eq('product_id', productId)
        .eq('warehouse_id', warehouseId)
        .maybeSingle();
    if (data == null) return null;
    return InventoryStockModel.fromJson(data);
  }

  // ============================================
  // INVENTORY TRANSACTIONS
  // ============================================
  Future<List<InventoryTransactionModel>> getTransactions({
    String? warehouseId,
    String? productId,
    String? transactionType,
    required int from,
    required int to,
  }) async {
    try {
      var query = _client.from(AppConstants.tableInventoryTransactions).select();

      if (warehouseId != null) query = query.eq('warehouse_id', warehouseId);
      if (productId != null) query = query.eq('product_id', productId);
      if (transactionType != null) {
        query = query.eq('transaction_type', transactionType);
      }

      final data = await query
          .order('created_at', ascending: false)
          .order('id')
          .range(from, to);
      debugPrint('GET TRANSACTIONS: ${data.length} rows');

      return (data as List)
          .map((e) => InventoryTransactionModel.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      debugPrint('GET TRANSACTIONS ERROR: $e');
      rethrow;
    }
  }

  /// إضافة حركة مخزنية (in / out / adjustment)
  ///
  /// الرصيد بيتحدث في قاعدة البيانات مع الحركة نفسها (trigger)،
  /// فالتطبيق ما بيلمسش جدول الرصيد عشان الكمية ما تتحسبش مرتين.
  Future<void> createTransaction(
    InventoryTransactionModel transaction,
  ) async {
    try {
      final payload = transaction.toJson();
      payload['created_by'] = _client.auth.currentUser?.id;
      await _client
          .from(AppConstants.tableInventoryTransactions)
          .insert(payload);
    } on PostgrestException catch (e) {
      debugPrint('CREATE TRANSACTION ERROR: ${e.code} - ${e.message}');
      if (e.code == '42501') {
        throw Exception('ليس لديك صلاحية لتسجيل حركة مخزون');
      }
      throw Exception(e.message);
    }
  }
}
