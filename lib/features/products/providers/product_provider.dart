import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/paging/paged_notifier.dart';

import '../models/product_model.dart';
import '../data/services/product_service.dart';

// ============================================
// Product Filter (عشان الفلترة)
// ============================================
class ProductFilter {
  final String? categoryId;
  final String? status; // active / inactive / null (all)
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
// Products List (مع الفلترة) — للاستخدام في شاشة المنتجات
// ============================================
class ProductsNotifier extends PagedNotifier<ProductModel> {
  @override
  bool get debounce => ref.read(productFilterProvider).search.isNotEmpty;

  @override
  Future<List<ProductModel>> Function(int, int) setup() {
    final filter = ref.watch(productFilterProvider);
    final service = ref.watch(productServiceProvider);
    return (from, to) => service.getProducts(
          categoryId: filter.categoryId,
          isActive: filter.status == null ? null : filter.status == 'active',
          search: filter.search,
          from: from,
          to: to,
        );
  }
}

final productsListProvider =
    AsyncNotifierProvider.autoDispose<ProductsNotifier, List<ProductModel>>(
        ProductsNotifier.new);

// ============================================
// 👇 كل المنتجات النشطة — بدون أي فلتر
// (للاستخدام في Dropdowns زي شاشة الفاتورة)
// ============================================
final allActiveProductsProvider =
    FutureProvider.autoDispose<List<ProductModel>>((ref) async {
  final service = ref.watch(productServiceProvider);
  return service.getProducts(isActive: true);
});

// ============================================
// كل المنتجات حتى الموقوفة — لعرض أسماء المنتجات في شاشات المخزون
// ============================================
final allProductsProvider =
    FutureProvider.autoDispose<List<ProductModel>>((ref) async {
  return ref.watch(productServiceProvider).getProducts();
});

// ============================================
// Product By ID
// ============================================
final productByIdProvider =
    FutureProvider.autoDispose.family<ProductModel?, String>((ref, id) async {
  final service = ref.watch(productServiceProvider);
  return service.getProductById(id);
});