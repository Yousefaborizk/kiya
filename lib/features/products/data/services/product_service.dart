import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/postgrest_utils.dart';
import '../../../../core/utils/storage_files.dart';
import '../../models/product_category_model.dart';
import '../../models/product_image_model.dart';
import '../../models/product_model.dart';

class ProductService {
  final SupabaseClient _client = Supabase.instance.client;

  // ============================================
  // PRODUCT CATEGORIES
  // ============================================
  Future<List<ProductCategoryModel>> getCategories() async {
    final data = await _client
        .from(AppConstants.tableProductCategories)
        .select()
        .eq('is_active', true)
        .order('name', ascending: true);
    return (data as List)
        .map((e) => ProductCategoryModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ProductCategoryModel> createCategory(
    ProductCategoryModel category,
  ) async {
    await _client
        .from(AppConstants.tableProductCategories)
        .insert(category.toJson());
    return category;
  }

  Future<void> updateCategory(
    String id,
    Map<String, dynamic> updates,
  ) async {
    await _client
        .from(AppConstants.tableProductCategories)
        .update(updates)
        .eq('id', id);
  }

  Future<void> deleteCategory(String id) async {
    await _client
        .from(AppConstants.tableProductCategories)
        .update({'is_active': false}).eq('id', id);
  }

  // ============================================
  // PRODUCTS
  // ============================================
  /// All matching products, or only rows [from] to [to] for a list that pages.
  Future<List<ProductModel>> getProducts({
    String? categoryId,
    String? search,
    bool? isActive,
    int? from,
    int? to,
  }) async {
    var query = _client.from(AppConstants.tableProducts).select();

    if (categoryId != null) query = query.eq('category_id', categoryId);
    if (isActive != null) query = query.eq('is_active', isActive);
    if (search != null && search.trim().isNotEmpty) {
      query = query.or(containsAnyFilter(['name', 'product_code'], search));
    }

    Future<List<Map<String, dynamic>>> page(int from, int to) => query
        .order('created_at', ascending: false)
        .order('id')
        .range(from, to);
    final data = from != null && to != null
        ? await page(from, to)
        : await fetchAllRows(page);
    return data.map(ProductModel.fromJson).toList();
  }

  Future<ProductModel?> getProductById(String id) async {
    final data = await _client
        .from(AppConstants.tableProducts)
        .select()
        .eq('id', id)
        .maybeSingle();
    if (data == null) return null;
    return ProductModel.fromJson(data);
  }

  Future<ProductModel> createProduct(ProductModel product) async {
    try {
      final payload = product.toJson();
      debugPrint('INSERT PRODUCT PAYLOAD: $payload');

      final data = await _client
          .from(AppConstants.tableProducts)
          .insert(payload)
          .select()
          .single();
      return ProductModel.fromJson(data);
    } catch (e) {
      debugPrint('CREATE PRODUCT ERROR: $e');
      rethrow;
    }
  }

  Future<ProductModel> updateProduct(
    String id,
    Map<String, dynamic> updates,
  ) async {
    final data = await _client
        .from(AppConstants.tableProducts)
        .update(updates)
        .eq('id', id)
        .select()
        .single();
    return ProductModel.fromJson(data);
  }

  Future<void> deleteProduct(String id) async {
    await _client
        .from(AppConstants.tableProducts)
        .update({'is_active': false}).eq('id', id);
  }

  // ============================================
  // PRODUCT IMAGES
  // ============================================
  Future<List<ProductImageModel>> getProductImages(String productId) async {
    final data = await _client
        .from(AppConstants.tableProductImages)
        .select()
        .eq('product_id', productId)
        .order('sort_order', ascending: true);
    return (data as List)
        .map((e) => ProductImageModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Uploads the pictures; the first one becomes the main picture when the
  /// product has none yet.
  Future<void> uploadProductImages(
    ProductModel product,
    List<XFile> files,
  ) async {
    final existing = await getProductImages(product.id);
    var order = existing.isEmpty ? 0 : existing.last.sortOrder + 1;
    var hasMain = (product.imageUrl ?? '').isNotEmpty;
    for (final file in files) {
      final url = await uploadPublicImage(
          AppConstants.bucketProductImages, product.id, file);
      await _client.from(AppConstants.tableProductImages).insert({
        'product_id': product.id,
        'image_url': url,
        'sort_order': order++,
      });
      if (!hasMain) {
        await updateProduct(product.id, {'image_url': url});
        hasMain = true;
      }
    }
  }

  /// Deletes a picture. When it was the main one, the next takes its place.
  Future<void> removeProductImage(
    ProductModel product,
    ProductImageModel image,
  ) async {
    await _client
        .from(AppConstants.tableProductImages)
        .delete()
        .eq('id', image.id);
    if (product.imageUrl == image.imageUrl) {
      final left = await getProductImages(product.id);
      await updateProduct(
          product.id, {'image_url': left.firstOrNull?.imageUrl});
    }
    await removePublicImage(AppConstants.bucketProductImages, image.imageUrl);
  }
}
