import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../features/products/providers/product_provider.dart';
import '../../../features/inventory/providers/warehouse_provider.dart';
import '../../../features/inventory/providers/inventory_provider.dart';
import '../../../widgets/employee_form_fields.dart';
import '../models/invoice_item_model.dart';
import '../models/invoice_model.dart';
import '../providers/sales_provider.dart';

class InvoiceFormScreen extends ConsumerStatefulWidget {
  const InvoiceFormScreen({super.key});

  @override
  ConsumerState<InvoiceFormScreen> createState() => _InvoiceFormScreenState();
}

class _InvoiceFormScreenState extends ConsumerState<InvoiceFormScreen> {
  final _formKey = GlobalKey<FormState>();
  String? _customerId;

  final _discountCtrl = TextEditingController(text: '0');
  final _taxCtrl = TextEditingController(text: '0');
  String _discountType = 'fixed';
  String _taxType = 'percentage';

  final List<InvoiceItemModel> _items = [];
  bool _isSaving = false;

  double get _subtotal =>
      _items.fold(0, (sum, item) => sum + (item.quantity * item.unitPrice));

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
    // ... (نفس الكود القديم)
  }

  Future<void> _addItem() async {
    // ... (نفس الكود القديم)
  }

  @override
  Widget build(BuildContext context) {
    final customersAsync = ref.watch(customersListProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text('add_invoice'.tr()),
        actions: [
          TextButton.icon(
            onPressed: _isSaving ? null : _save,
            icon: _isSaving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Icon(Icons.save, color: Theme.of(context).colorScheme.onSurface),
            label: Text(
              'save'.tr(),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
            ),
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
                              DropdownMenuItem(
                                value: null,
                                child: Text('select_customer'.tr()),
                              ),
                              ...customers.map(
                                (c) => DropdownMenuItem(
                                  value: c.id,
                                  child: Text(c.name),
                                ),
                              ),
                            ],
                            onChanged: (v) => setState(() => _customerId = v),
                            validator: (v) =>
                                v == null ? 'required'.tr() : null,
                          ),
                          loading: () => const LinearProgressIndicator(),
                          error: (_, __) => Text('error_label'
                              .tr(args: ['Error loading customers'])),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 32),
                  FormSection(
                    title: 'invoice_items'.tr(),
                    children: [
                      ..._items.map((item) => ListTile(
                            title: Text(item.productName ?? '-'),
                            subtitle: Text(
                              '${item.quantity} x ${item.unitPrice} = ${item.total}\nالمخزن: ${item.warehouseName ?? "-"}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: AppColors.error),
                              onPressed: () {
                                setState(() => _items.remove(item));
                              },
                            ),
                          )),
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
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                        RegExp(r'^\d*\.?\d*')),
                                  ],
                                  decoration: InputDecoration(
                                    labelText: 'discount'.tr(),
                                    prefixIcon:
                                        const Icon(Icons.discount_outlined),
                                  ),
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
                                    DropdownMenuItem(
                                        value: 'fixed', child: Text('EGP')),
                                    DropdownMenuItem(
                                        value: 'percentage', child: Text('%')),
                                  ],
                                  onChanged: (v) => setState(
                                      () => _discountType = v ?? 'fixed'),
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
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                        RegExp(r'^\d*\.?\d*')),
                                  ],
                                  decoration: InputDecoration(
                                    labelText: 'tax'.tr(),
                                    prefixIcon:
                                        const Icon(Icons.receipt_long_outlined),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ),
                              const SizedBox(width: 12),
                              SizedBox(
                                width: 100,
                                child: DropdownButtonFormField<String>(
                                  initialValue: _taxType,
                                  decoration: const InputDecoration(),
                                  items: const [
                                    DropdownMenuItem(
                                        value: 'fixed', child: Text('EGP')),
                                    DropdownMenuItem(
                                        value: 'percentage', child: Text('%')),
                                  ],
                                  onChanged: (v) => setState(
                                      () => _taxType = v ?? 'percentage'),
                                ),
                              ),
                            ],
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
                          _TotalRow(
                              label: 'subtotal'.tr(),
                              value: _subtotal.toStringAsFixed(2)),
                          _TotalRow(
                              label: 'discount'.tr(),
                              value:
                                  '- ${_calculatedDiscount.toStringAsFixed(2)}',
                              valueColor: AppColors.error),
                          _TotalRow(
                              label: 'tax'.tr(),
                              value: '+ ${_calculatedTax.toStringAsFixed(2)}',
                              valueColor: AppColors.success),
                          const Divider(),
                          _TotalRow(
                            label: 'total'.tr(),
                            value: _total.toStringAsFixed(2),
                            isBold: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: _isSaving ? null : _save,
                    icon: const Icon(Icons.save),
                    label: Text('save_invoice'.tr()),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                  ),
                ],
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
          Text(
            label,
            style: TextStyle(
              fontSize: isBold ? 16 : 14,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: isBold ? 16 : 14,
              fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
              color: valueColor ?? (isBold ? Theme.of(context).colorScheme.primary : null),
            ),
          ),
        ],
      ),
    );
  }
}