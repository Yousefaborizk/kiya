// lib/features/sales/screens/invoice_form_screen.dart

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../admin/providers/admin_providers.dart';
import '../../../features/crm/providers/crm_providers.dart';
import '../../../features/inventory/models/warehouse_model.dart';
import '../../../features/inventory/providers/warehouse_provider.dart';
import '../../../features/products/models/product_model.dart';
import '../../../features/products/providers/product_provider.dart';
import '../../../widgets/employee_form_fields.dart';
import '../../../widgets/shared/app_shell.dart';
import '../models/invoice_item_model.dart';
import '../models/invoice_model.dart';
import '../providers/sales_provider.dart';

class InvoiceFormScreen extends ConsumerStatefulWidget {
  /// Chosen in advance when the invoice is made from a deal.
  final String? customerId;
  final String? dealId;

  const InvoiceFormScreen({super.key, this.customerId, this.dealId});

  @override
  ConsumerState<InvoiceFormScreen> createState() => _InvoiceFormScreenState();
}

class _InvoiceFormScreenState extends ConsumerState<InvoiceFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late String? _customerId = widget.customerId;

  final _discountCtrl = TextEditingController(text: '0');
  final _taxCtrl = TextEditingController(text: '0');
  String _discountType = 'fixed';
  String _taxType = 'percentage';

  final List<InvoiceItemModel> _items = [];
  bool _isSaving = false;

  // ═══════════════════ الحسابات ═══════════════════
  double get _subtotal => _items.fold(0, (sum, item) => sum + item.subtotal);

  double get _calculatedDiscount {
    final val = double.tryParse(_discountCtrl.text) ?? 0;
    if (_discountType == 'percentage') {
      final calc = _subtotal * (val / 100);
      return calc > _subtotal ? _subtotal : calc;
    }
    return val > _subtotal ? _subtotal : val;
  }

  double get _calculatedTax {
    final val = double.tryParse(_taxCtrl.text) ?? 0;
    final afterDiscount = _subtotal - _calculatedDiscount;
    if (_taxType == 'percentage') {
      return afterDiscount * (val / 100);
    }
    return val;
  }

  double get _total => _subtotal - _calculatedDiscount + _calculatedTax;

  @override
  void dispose() {
    _discountCtrl.dispose();
    _taxCtrl.dispose();
    super.dispose();
  }

  String _generateInvoiceNumber() {
    final now = DateTime.now();
    final y = now.year;
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    final h = now.hour.toString().padLeft(2, '0');
    final min = now.minute.toString().padLeft(2, '0');
    final sec = now.second.toString().padLeft(2, '0');
    final ms = now.millisecond.toString().padLeft(3, '0');
    return 'INV-$y$m$d-$h$min$sec$ms';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    if (_customerId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('select_customer'.tr()), backgroundColor: AppColors.error),
      );
      return;
    }

    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أضف منتج واحد على الأقل للفاتورة'), backgroundColor: AppColors.error),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final now = DateTime.now();

      final invoice = InvoiceModel(
        id: '',
        invoiceNumber: _generateInvoiceNumber(),
        customerId: _customerId,
        invoiceDate: now,
        dueDate: now.add(const Duration(days: 30)),
        subtotal: _subtotal,
        discount: _calculatedDiscount,
        tax: _calculatedTax,
        total: _total,
        paidAmount: 0,
        status: 'issued',
        createdAt: now,
        updatedAt: now,
      );

      final service = ref.read(salesServiceProvider);

      final invoiceId = await service.createInvoice(invoice, _items);

      // The invoice is saved by now: a failed link must not look like a failed
      // invoice, or the user would save it twice.
      if (widget.dealId != null) {
        try {
          await ref
              .read(crmServiceProvider)
              .linkInvoice(widget.dealId!, invoiceId);
        } catch (e) {
          debugPrint('LINK DEAL ERROR: $e');
        }
        if (mounted) refreshCrm(ref);
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('✅ تم حفظ الفاتورة بنجاح'), backgroundColor: AppColors.success),
      );

      ref.invalidate(invoicesListProvider);
      if (widget.dealId != null) {
        context.canPop()
            ? context.pop()
            : context.go('/crm/deals/${widget.dealId}');
      } else {
        context.go('/sales');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _addItem() async {
    final productsService = ref.read(productServiceProvider);
    final inventoryService = ref.read(inventoryServiceProvider);

    List<ProductModel> products = [];
    List<WarehouseModel> warehouses = [];

    try {
      products = await productsService.getProducts(isActive: true);
      warehouses = await inventoryService.getWarehouses();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('خطأ في تحميل البيانات: $e'), backgroundColor: AppColors.error),
        );
      }
      return;
    }

    if (!mounted) return;

    if (products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('⚠️ لا توجد منتجات. أضف منتجات أولاً من شاشة المنتجات.'), backgroundColor: AppColors.warning),
      );
      return;
    }

    if (warehouses.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('⚠️ لا توجد مخازن. أضف مخزن أولاً من شاشة المخازن.'), backgroundColor: AppColors.warning),
      );
      return;
    }

    final qtyCtrl = TextEditingController(text: '1');
    final priceCtrl = TextEditingController();
    final detailsCtrl = TextEditingController();
    
    String? selectedProductId;
    String? selectedWarehouseId;

    final result = await showDialog<InvoiceItemModel>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          
          ProductModel? currentProduct;
          if (selectedProductId != null) {
            currentProduct = products.firstWhere((x) => x.id == selectedProductId);
          }

          void onProductChanged(String? pid) {
            setDialogState(() {
              selectedProductId = pid;
              if (pid != null) {
                final p = products.firstWhere((x) => x.id == pid);
                priceCtrl.text = p.sellingPrice.toString();
                detailsCtrl.text = p.description ?? ''; 
              } else {
                detailsCtrl.clear();
              }
            });
          }

          return AlertDialog(
            title: const Text('إضافة صنف'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selectedProductId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'المنتج',
                        prefixIcon: Icon(Icons.inventory_2_outlined),
                      ),
                      items: products
                          .map(
                            (p) => DropdownMenuItem(
                              value: p.id,
                              child: Text(
                                p.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: onProductChanged,
                    ),
                    
                    if (currentProduct != null) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: detailsCtrl,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: 'تفاصيل المنتج',
                          hintText: 'اكتب تفاصيل إضافية للصنف هنا (اختياري)',
                          alignLabelWithHint: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          filled: true,
                          fillColor: Theme.of(ctx).colorScheme.primary.withValues(alpha: 0.05),
                        ),
                      ),
                    ],

                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: selectedWarehouseId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'المخزن',
                        prefixIcon: Icon(Icons.warehouse_outlined),
                      ),
                      items: warehouses
                          .map(
                            (w) => DropdownMenuItem(
                              value: w.id,
                              child: Text(
                                w.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) =>
                          setDialogState(() => selectedWarehouseId = v),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: qtyCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'الكمية',
                        prefixIcon: Icon(Icons.numbers),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: priceCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'سعر الوحدة',
                        prefixIcon: Icon(Icons.attach_money),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                onPressed: () {
                  if (selectedProductId == null) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(content: Text('اختر منتج'), backgroundColor: AppColors.error),
                    );
                    return;
                  }
                  if (selectedWarehouseId == null) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(content: Text('اختر مخزن'), backgroundColor: AppColors.error),
                    );
                    return;
                  }
                  final qty = double.tryParse(qtyCtrl.text) ?? 0;
                  final price = double.tryParse(priceCtrl.text) ?? 0;
                  if (qty <= 0) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(content: Text('الكمية لازم تكون أكبر من صفر'), backgroundColor: AppColors.error),
                    );
                    return;
                  }
                  if (price <= 0) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      const SnackBar(content: Text('السعر لازم يكون أكبر من صفر'), backgroundColor: AppColors.error),
                    );
                    return;
                  }

                  final product = products.firstWhere((p) => p.id == selectedProductId);
                  final warehouse = warehouses.firstWhere((w) => w.id == selectedWarehouseId);

                  // 👇 التعديل هنا: مقارنة النص لتحديد هل نرسل null أم النص المعدل
                  final currentDetails = detailsCtrl.text.trim();
                  final originalDescription = product.description?.trim() ?? '';
                  final finalDescription = (currentDetails.isEmpty || currentDetails == originalDescription) 
                      ? null 
                      : currentDetails;

                  final item = InvoiceItemModel(
                    invoiceId: '',
                    productId: selectedProductId!,
                    productName: product.name,
                    warehouseId: selectedWarehouseId!,
                    warehouseName: warehouse.name,
                    quantity: qty,
                    unitPrice: price,
                    description: finalDescription, // 👈
                  );
                  Navigator.pop(ctx, item);
                },
                child: const Text('إضافة'),
              ),
            ],
          );
        },
      ),
    );

    qtyCtrl.dispose();
    priceCtrl.dispose();
    detailsCtrl.dispose();

    if (result != null) {
      setState(() => _items.add(result));
    }
  }

  @override
  Widget build(BuildContext context) {
    final customersAsync = ref.watch(allCustomersProvider);
    final suggestedTax = parseAmount(ref
                .watch(settingsProvider)
                .valueOrNull?['tax_percentage'] ??
            '') ??
        0;

    return AppShell(
      currentRoute: '/sales',
      child: Scaffold(
        appBar: AppBar(
          title: Text('add_invoice'.tr()),
          actions: [
            TextButton.icon(
              onPressed: _isSaving ? null : _save,
              icon: _isSaving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Icon(Icons.save, color: Theme.of(context).colorScheme.onSurface),
              label: Text('save'.tr(), style: TextStyle(color: Theme.of(context).colorScheme.onSurface)),
            ),
          ],
        ),
        body: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 900),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FormSection(
                      title: 'customer_info'.tr(),
                      children: [
                        LabeledField(
                          label: 'customer'.tr(),
                          child: customersAsync.when(
                            data: (customers) => DropdownButtonFormField<String>(
                              initialValue: _customerId,
                              decoration: const InputDecoration(),
                              items: [
                                DropdownMenuItem(value: null, child: Text('select_customer'.tr())),
                                ...customers.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))),
                              ],
                              onChanged: (v) => setState(() => _customerId = v),
                              validator: (v) => v == null ? 'required'.tr() : null,
                            ),
                            loading: () => const LinearProgressIndicator(),
                            error: (_, __) => Text('error_label'.tr(args: ['Error loading customers'])),
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 32),
                    FormSection(
                      title: 'invoice_items'.tr(),
                      children: [
                        ..._items.map(
                          (item) => ListTile(
                            title: Text(item.displayName),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (item.description != null && item.description!.isNotEmpty)
                                  Text(
                                    item.description!,
                                    style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.primary),
                                  ),
                                Text(
                                  '${item.quantity} × ${item.unitPrice.toStringAsFixed(2)} = ${item.total.toStringAsFixed(2)}\n'
                                  'المخزن: ${item.warehouseName ?? "-"}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, color: AppColors.error),
                              onPressed: () => setState(() => _items.remove(item)),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _addItem,
                          icon: const Icon(Icons.add),
                          label: Text('add_item'.tr()),
                        ),
                      ],
                    ),
                    const Divider(height: 32),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _discountCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                                    decoration: InputDecoration(labelText: 'discount'.tr(), prefixIcon: const Icon(Icons.discount_outlined)),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                SizedBox(
                                  width: 100,
                                  child: DropdownButtonFormField<String>(
                                    initialValue: _discountType,
                                    decoration: const InputDecoration(),
                                    items: const [
                                      DropdownMenuItem(value: 'fixed', child: Text('EGP')),
                                      DropdownMenuItem(value: 'percentage', child: Text('%')),
                                    ],
                                    onChanged: (v) => setState(() => _discountType = v ?? 'fixed'),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _taxCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                                    decoration: InputDecoration(labelText: 'tax'.tr(), prefixIcon: const Icon(Icons.receipt_long_outlined)),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                SizedBox(
                                  width: 100,
                                  child: DropdownButtonFormField<String>(
                                    key: ValueKey('tax-$_taxType'),
                                    initialValue: _taxType,
                                    decoration: const InputDecoration(),
                                    items: const [
                                      DropdownMenuItem(value: 'fixed', child: Text('EGP')),
                                      DropdownMenuItem(value: 'percentage', child: Text('%')),
                                    ],
                                    onChanged: (v) => setState(() => _taxType = v ?? 'percentage'),
                                  ),
                                ),
                              ],
                            ),
                            if (suggestedTax > 0 && _taxCtrl.text == '0')
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: TextButton.icon(
                                  icon: const Icon(Icons.percent, size: 16),
                                  label: Text('tax_apply'.tr(args: [
                                    formatNumber(suggestedTax),
                                  ])),
                                  onPressed: () => setState(() {
                                    _taxType = 'percentage';
                                    _taxCtrl.text = formatNumber(suggestedTax);
                                  }),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            _TotalRow(label: 'subtotal'.tr(), value: _subtotal.toStringAsFixed(2)),
                            _TotalRow(label: 'discount'.tr(), value: '- ${_calculatedDiscount.toStringAsFixed(2)}', valueColor: AppColors.error),
                            _TotalRow(label: 'tax'.tr(), value: '+ ${_calculatedTax.toStringAsFixed(2)}', valueColor: AppColors.success),
                            const Divider(),
                            _TotalRow(label: 'total'.tr(), value: _total.toStringAsFixed(2), isBold: true),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton.icon(
                      onPressed: _isSaving ? null : _save,
                      icon: const Icon(Icons.save),
                      label: Text('save_invoice'.tr()),
                      style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  final String label;
  final String value;
  final bool isBold;
  final Color? valueColor;

  const _TotalRow({
    required this.label,
    required this.value,
    this.isBold = false,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: isBold ? 16 : 14, fontWeight: isBold ? FontWeight.bold : FontWeight.normal)),
          Text(value, style: TextStyle(fontSize: isBold ? 16 : 14, fontWeight: isBold ? FontWeight.bold : FontWeight.normal, color: valueColor ?? (isBold ? Theme.of(context).colorScheme.primary : null))),
        ],
      ),
    );
  }
}