// lib/features/sales/models/invoice_item_model.dart

class InvoiceItemModel {
  final String? id;
  final String invoiceId;
  final String productId;
  final String? productName;
  final String? warehouseId;
  final String? warehouseName;
  final double quantity;
  final double unitPrice;
  final double discount;
  final String? description; 

  InvoiceItemModel({
    this.id,
    required this.invoiceId,
    required this.productId,
    this.productName,
    this.warehouseId,
    this.warehouseName,
    required this.quantity,
    required this.unitPrice,
    this.discount = 0,
    this.description,
  });

  /// الإجمالي قبل الخصم = الكمية × سعر الوحدة
  double get subtotal => quantity * unitPrice;

  /// الإجمالي بعد الخصم
  double get total => subtotal - discount;

  /// للعرض السريع
  String get displayName => productName ?? 'منتج';

  factory InvoiceItemModel.fromJson(Map<String, dynamic> json) {
    final productMap = json['products'] as Map<String, dynamic>?;
    
    // 👇 الحكاية الذكية: لو اللي جاي من الفاتورة (description) فاضي أو null،
    // بنجيب وصف المنتج الأصلي من جدول المنتجات.
    String? itemDescription = json['description']?.toString();
    if (itemDescription == null || itemDescription.trim().isEmpty) {
      itemDescription = productMap?['description']?.toString();
    }

    return InvoiceItemModel(
      id: json['id']?.toString(),
      invoiceId: json['invoice_id']?.toString() ?? '',
      productId: json['product_id']?.toString() ?? '',
      productName: productMap?['name']?.toString(), 
      warehouseId: json['warehouse_id']?.toString(),
      warehouseName: json['warehouses'] != null 
          ? (json['warehouses'] as Map<String, dynamic>)['name']?.toString()
          : null,
      quantity: (json['quantity'] as num?)?.toDouble() ?? 0,
      unitPrice: (json['unit_price'] as num?)?.toDouble() ?? 0,
      discount: (json['discount'] as num?)?.toDouble() ?? 0,
      description: itemDescription,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      if (id != null) 'id': id,
      'invoice_id': invoiceId,
      'product_id': productId,
      'warehouse_id': warehouseId,
      'quantity': quantity,
      'unit_price': unitPrice,
      'discount': discount,
      'total': total,
      'description': description,
    };
  }

  InvoiceItemModel copyWith({
    String? id,
    String? invoiceId,
    String? productId,
    String? productName,
    String? warehouseId,
    String? warehouseName,
    double? quantity,
    double? unitPrice,
    double? discount,
    String? description,
  }) {
    return InvoiceItemModel(
      id: id ?? this.id,
      invoiceId: invoiceId ?? this.invoiceId,
      productId: productId ?? this.productId,
      productName: productName ?? this.productName,
      warehouseId: warehouseId ?? this.warehouseId,
      warehouseName: warehouseName ?? this.warehouseName,
      quantity: quantity ?? this.quantity,
      unitPrice: unitPrice ?? this.unitPrice,
      discount: discount ?? this.discount,
      description: description ?? this.description,
    );
  }
}