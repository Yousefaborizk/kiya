import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/access/app_access.dart';
import '../../../core/theme/app_theme.dart';
import '../../../providers/current_role_provider.dart';
import '../../admin/providers/admin_providers.dart';
import '../../../widgets/shared/app_shell.dart';
import '../models/payment_model.dart';
import '../providers/sales_provider.dart';
import '../services/invoice_pdf_service.dart';

class InvoiceDetailsScreen extends ConsumerStatefulWidget {
  final String invoiceId;

  const InvoiceDetailsScreen({super.key, required this.invoiceId});

  @override
  ConsumerState<InvoiceDetailsScreen> createState() =>
      _InvoiceDetailsScreenState();
}

class _InvoiceDetailsScreenState extends ConsumerState<InvoiceDetailsScreen> {
  Future<void> _showAddPaymentDialog() async {
    final invoice = ref.read(invoiceByIdProvider(widget.invoiceId)).valueOrNull;
    if (invoice == null) return;

    final remaining = double.parse(
      (invoice.total - invoice.paidAmount).toStringAsFixed(2),
    );
    if (remaining <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('الفاتورة مسددة بالكامل')),
      );
      return;
    }

    final amountCtrl = TextEditingController();
    final referenceCtrl = TextEditingController();
    String method = 'cash';
    String? errorText;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('add_payment'.tr()),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'المتبقي: ${remaining.toStringAsFixed(2)} EGP',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: amountCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'amount'.tr(),
                    errorText: errorText,
                  ),
                  onChanged: (_) {
                    if (errorText != null) {
                      setDialogState(() => errorText = null);
                    }
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: InputDecoration(labelText: 'payment_method'.tr()),
                  items: [
                    DropdownMenuItem(value: 'cash', child: Text('cash'.tr())),
                    DropdownMenuItem(value: 'card', child: Text('card'.tr())),
                    DropdownMenuItem(
                      value: 'bank_transfer',
                      child: Text('bank_transfer'.tr()),
                    ),
                  ],
                  onChanged: (v) => method = v ?? method,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: referenceCtrl,
                  decoration: InputDecoration(labelText: 'reference'.tr()),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('cancel_btn'.tr()),
            ),
            ElevatedButton(
              onPressed: () {
                final amount = double.tryParse(amountCtrl.text.trim());
                if (amount == null || amount <= 0) {
                  setDialogState(() => errorText = 'أدخل مبلغاً صحيحاً');
                  return;
                }
                if (amount > remaining) {
                  setDialogState(
                    () => errorText =
                        'المبلغ أكبر من المتبقي (${remaining.toStringAsFixed(2)})',
                  );
                  return;
                }
                Navigator.pop(context, true);
              },
              child: Text('save'.tr()),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      try {
        final payment = PaymentModel(
          id: '',
          invoiceId: widget.invoiceId,
          amount: double.parse(amountCtrl.text.trim()),
          paymentDate: DateTime.now(),
          paymentMethod: method,
          reference: referenceCtrl.text.trim().isEmpty
              ? null
              : referenceCtrl.text.trim(),
          createdAt: DateTime.now(),
        );
        await ref.read(salesServiceProvider).createPayment(payment);

        ref.invalidate(invoiceByIdProvider(widget.invoiceId));
        ref.invalidate(paymentsListProvider(widget.invoiceId));
        ref.invalidate(invoicesListProvider);

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('payment_added'.tr()),
              backgroundColor: AppColors.success,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          final msg = e.toString().replaceAll('Exception: ', '');
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(msg), backgroundColor: AppColors.error),
          );
        }
      }
    }
  }

  bool _cancelling = false;

  Future<void> _cancelInvoice() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('cancel_invoice'.tr()),
        content: Text('cancel_invoice_confirm'.tr()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('no_btn'.tr()),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'cancel_invoice'.tr(),
              style: const TextStyle(color: AppColors.error),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _cancelling = true);
    try {
      await ref.read(salesServiceProvider).cancelInvoice(widget.invoiceId);
      ref.invalidate(invoiceByIdProvider(widget.invoiceId));
      ref.invalidate(invoicesListProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('invoice_cancelled'.tr()),
          backgroundColor: AppColors.success,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: AppColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  Future<void> _printInvoice() async {
    final invoice = ref.read(invoiceByIdProvider(widget.invoiceId)).valueOrNull;
    if (invoice != null) {
      Map<String, String> settings;
      try {
        settings = await ref.read(settingsProvider.future);
      } catch (_) {
        settings = const {};
      }
      if (!mounted) return;
      String setting(String key) => settings[key]?.trim() ?? '';
      await InvoicePdfService.generateAndPrint(
        invoice,
        companyName: ref.read(companyNameProvider),
        companyLines: [
          setting('company_address'),
          setting('company_phone'),
          if (setting('company_tax_number').isNotEmpty)
            'Tax No: ${setting('company_tax_number')}',
        ].where((l) => l.isNotEmpty).toList(),
      );
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('جاري تحميل بيانات الفاتورة...')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canPay = ref.watch(canProvider(AppAction.recordPayments));
    final canCancel = ref.watch(canProvider(AppAction.cancelInvoices));
    final invoiceAsync = ref.watch(invoiceByIdProvider(widget.invoiceId));
    final theme = Theme.of(context);

    return AppShell(
      currentRoute: '/sales',
      child: Scaffold(
        appBar: AppBar(
          title: Text('invoice_details'.tr()),
          automaticallyImplyLeading: false,
          leading: pageLeading(context),
          actions: [
            IconButton(
              icon: const Icon(Icons.print),
              tooltip: 'print_invoice'.tr(),
              onPressed: _printInvoice,
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'refresh'.tr(),
              onPressed: () =>
                  ref.invalidate(invoiceByIdProvider(widget.invoiceId)),
            ),
          ],
        ),
        body: invoiceAsync.when(
          data: (invoice) {
            if (invoice == null) {
              return Center(child: Text('invoice_not_found'.tr()));
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    invoice.invoiceNumber ?? '-',
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    invoice.customerName ?? '-',
                                    style: TextStyle(
                                      color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                                    ),
                                  ),
                                ],
                              ),
                              _StatusBadge(status: invoice.status),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'invoice_items'.tr(),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const Divider(height: 24),
                              
                              // 👇 عرض البنود مع التفاصيل
                              if (invoice.items != null)
                                ...invoice.items!.map((item) => Padding(
                                      padding: const EdgeInsets.only(bottom: 12),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  item.productName ?? '-',
                                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                                ),
                                              ),
                                              Text(
                                                '${item.quantity} x ${item.unitPrice} = ${item.total}',
                                              ),
                                            ],
                                          ),
                                          // عرض الوصف
                                          if (item.description != null && item.description!.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              item.description!,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ))
                              else
                                Text('no_items'.tr()),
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
                                value: invoice.subtotal.toStringAsFixed(2),
                              ),
                              if (invoice.discount > 0)
                                _TotalRow(
                                  label: 'discount'.tr(),
                                  value:
                                      '-${invoice.discount.toStringAsFixed(2)}',
                                ),
                              _TotalRow(
                                label: 'tax'.tr(),
                                value: invoice.tax.toStringAsFixed(2),
                              ),
                              const Divider(),
                              _TotalRow(
                                label: 'total'.tr(),
                                value: invoice.total.toStringAsFixed(2),
                                isBold: true,
                              ),
                              _TotalRow(
                                label: 'paid_amount'.tr(),
                                value: invoice.paidAmount.toStringAsFixed(2),
                              ),
                              _TotalRow(
                                label: 'remaining'.tr(),
                                value: (invoice.total - invoice.paidAmount)
                                    .toStringAsFixed(2),
                                isBold: true,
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
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'payments'.tr(),
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  if (canPay && invoice.status != 'cancelled')
                                    TextButton.icon(
                                      onPressed: _showAddPaymentDialog,
                                      icon: const Icon(Icons.add, size: 18),
                                      label: Text('add_payment'.tr()),
                                    ),
                                ],
                              ),
                              const Divider(height: 24),
                              _PaymentsList(invoiceId: widget.invoiceId),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      ElevatedButton.icon(
                        onPressed: _printInvoice,
                        icon: const Icon(Icons.print),
                        label: Text('print_invoice'.tr()),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                      ),
                      if (canCancel &&
                          invoice.status == 'issued' &&
                          invoice.paidAmount <= 0) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: _cancelling ? null : _cancelInvoice,
                          icon: const Icon(Icons.cancel_outlined),
                          label: Text('cancel_invoice'.tr()),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.error,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) =>
              Center(child: Text('error_label'.tr(args: [e.toString()]))),
        ),
      ),
    );
  }
}

class _PaymentsList extends ConsumerWidget {
  final String invoiceId;
  const _PaymentsList({required this.invoiceId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paymentsAsync = ref.watch(paymentsListProvider(invoiceId));

    return paymentsAsync.when(
      data: (payments) {
        if (payments.isEmpty) {
          return Text('no_payments'.tr());
        }
        return Column(
          children: payments
              .map((p) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading:
                        const Icon(Icons.payment, color: AppColors.success),
                    title: Text('${p.amount.toStringAsFixed(2)} EGP'),
                    subtitle: Text(
                        '${p.paymentDate.toIso8601String().split('T').first} • ${p.paymentMethod ?? ''}'),
                  ))
              .toList(),
        );
      },
      loading: () => const LinearProgressIndicator(),
      error: (e, _) => Text('error_label'.tr(args: [e.toString()])),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String status;
  const _StatusBadge({required this.status});

  Color _getColor(BuildContext context) {
    switch (status) {
      case 'paid':
        return AppColors.success;
      case 'partially_paid':
        return AppColors.warning;
      case 'cancelled':
        return AppColors.error;
      default:
        return AppColors.info;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _getColor(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status.tr(),
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  final String label;
  final String value;
  final bool isBold;

  const _TotalRow({
    required this.label,
    required this.value,
    this.isBold = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: isBold ? 16 : 14,
                  fontWeight: isBold ? FontWeight.bold : FontWeight.normal)),
          Text(value,
              style: TextStyle(
                  fontSize: isBold ? 16 : 14,
                  fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
                  color: isBold ? theme.colorScheme.primary : null)),
        ],
      ),
    );
  }
}