import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/constants/app_constants.dart';
import '../models/product_model.dart';
import '../data/services/product_service.dart';

// ============================================
// Product Filter (عشان الفلترة)
// ============================================
class ProductFilter {
  final String? categoryId;
  final String? status; // 👈 ضفناها عشان تفلتر النشط وغير النشط
  final String search;

  const ProductFilter({
    this.categoryId,
    this.status,
    this.search = '',
  });

  ProductFilter copyWith({
    String? categoryId,
    String? status,
    String? search,
    bool clearCategory = false,
    bool clearStatus = false,
  }) {
    return ProductFilter(
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      status: clearStatus ? null : (status ?? this.status),
      search: search ?? this.search,
    );
  }
}

// ============================================
// Service Provider
// ============================================
final productServiceProvider = Provider<ProductService>((ref) {
  return ProductService();
});

// ============================================
// Filter Provider
// ============================================
final productFilterProvider =
    StateProvider<ProductFilter>((ref) => const ProductFilter());

// ============================================
// Products List (مع الفلترة)
// ============================================
final productsListProvider =
    FutureProvider.autoDispose<List<ProductModel>>((ref) async {
  final filter = ref.watch(productFilterProvider);
  final service = ref.watch(productServiceProvider);

  return service.getProducts(
    categoryId: filter.categoryId,
    isActive: filter.status == 'active'
        ? true
        : (filter.status == 'inactive' ? false : null),
    search: filter.search.isEmpty ? null : filter.search,
  );
});

// ============================================
// Product By ID
// ============================================
final productByIdProvider =
    FutureProvider.autoDispose.family<ProductModel?, String>((ref, id) async {
  final service = ref.watch(productServiceProvider);
  return service.getProductById(id);
});