import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/formatters.dart';
import '../../../widgets/shared/page_parts.dart';
import '../../organization/record_config.dart';
import '../data/finance_service.dart';
import '../providers/finance_providers.dart';
import 'expenses_screen.dart';
import 'money_filter_bar.dart';

class ExpenseFormScreen extends ConsumerWidget {
  final String? expenseId;
  const ExpenseFormScreen({super.key, this.expenseId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = expenseId;
    return AppPage(
      route: '/expenses',
      title: (id == null ? 'expense_add' : 'expense_edit').tr(),
      body: id == null
          ? const _ExpenseForm()
          : AsyncBody(
              value: ref.watch(expenseByIdProvider(id)),
              onRetry: () => ref.invalidate(expenseByIdProvider(id)),
              builder: (e) => e == null
                  ? Center(child: Text('no_data'.tr()))
                  : _ExpenseForm(expense: e),
            ),
    );
  }
}

class _ExpenseForm extends ConsumerStatefulWidget {
  final ExpenseModel? expense;
  const _ExpenseForm({this.expense});

  @override
  ConsumerState<_ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends ConsumerState<_ExpenseForm> {
  final _formKey = GlobalKey<FormState>();
  late final _description =
      TextEditingController(text: widget.expense?.description);
  late final _amount = TextEditingController(
      text: widget.expense == null
          ? ''
          : widget.expense!.amount.toStringAsFixed(2));
  late final _reference =
      TextEditingController(text: widget.expense?.reference);
  late final _notes = TextEditingController(text: widget.expense?.notes);
  late DateTime _date = widget.expense?.date ?? DateTime.now();
  late String? _accountId = widget.expense?.accountId;
  late String? _branchId = widget.expense?.branchId;
  late String _method = widget.expense?.paymentMethod ?? 'cash';
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_description, _amount, _reference, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    String? text(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    try {
      await ref.read(financeServiceProvider).saveExpense(ExpenseModel(
            id: widget.expense?.id ?? '',
            date: _date,
            description: _description.text.trim(),
            amount: parseAmount(_amount.text)!,
            accountId: _accountId!,
            paymentMethod: _method,
            reference: text(_reference),
            notes: text(_notes),
            branchId: _branchId,
          ));
      refreshAfterExpense(ref);
      if (!mounted) return;
      showMessage(context, 'saved'.tr());
      context.canPop() ? context.pop() : context.go('/expenses');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, errorText(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(expenseAccountsProvider).valueOrNull ?? const [];
    final branches =
        ref.watch(recordsProvider('branches')).valueOrNull ?? const [];
    const gap = SizedBox(height: 16);

    return Form(
      key: _formKey,
      child: PageColumn(
        maxWidth: 640,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _description,
                    decoration: InputDecoration(
                        labelText: '${'expense_description'.tr()} *'),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'required'.tr() : null,
                  ),
                  gap,
                  TextFormField(
                    controller: _amount,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                        labelText: '${'amount'.tr()} *', suffixText: 'EGP'),
                    validator: (v) => (parseAmount(v ?? '') ?? 0) <= 0
                        ? 'invalid_amount'.tr()
                        : null,
                  ),
                  gap,
                  DropdownButtonFormField<String>(
                    key: ValueKey('accounts-${accounts.length}'),
                    initialValue: accounts.any((a) => a.id == _accountId)
                        ? _accountId
                        : null,
                    isExpanded: true,
                    decoration: InputDecoration(
                        labelText: '${'expense_account'.tr()} *'),
                    items: [
                      for (final a in accounts)
                        DropdownMenuItem(
                            value: a.id,
                            child: Text('${a.code}  '
                                '${a.getLocalizedName(context.locale.languageCode)}')),
                    ],
                    validator: (v) => v == null ? 'required'.tr() : null,
                    onChanged: (v) => _accountId = v,
                  ),
                  gap,
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _date,
                        firstDate: DateTime(2015),
                        lastDate: DateTime.now(),
                      );
                      if (picked != null) setState(() => _date = picked);
                    },
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'expense_date'.tr(),
                        suffixIcon: const Icon(Icons.calendar_today, size: 18),
                      ),
                      child: Text(formatDate(_date)),
                    ),
                  ),
                  gap,
                  DropdownButtonFormField<String>(
                    initialValue: _method,
                    decoration:
                        InputDecoration(labelText: 'payment_method'.tr()),
                    items: [
                      for (final m in paymentMethods)
                        DropdownMenuItem(value: m, child: Text(m.tr())),
                    ],
                    onChanged: (v) => _method = v ?? _method,
                  ),
                  if (branches.isNotEmpty) ...[
                    gap,
                    DropdownButtonFormField<String?>(
                      key: ValueKey('branches-${branches.length}'),
                      initialValue: branches.any((b) => b['id'] == _branchId)
                          ? _branchId
                          : null,
                      decoration:
                          InputDecoration(labelText: 'field_branch'.tr()),
                      items: [
                        DropdownMenuItem(value: null, child: Text('none'.tr())),
                        for (final b in branches)
                          DropdownMenuItem(
                              value: b['id'] as String,
                              child: Text(b['name'] as String)),
                      ],
                      onChanged: (v) => _branchId = v,
                    ),
                  ],
                  gap,
                  TextFormField(
                    controller: _reference,
                    decoration: InputDecoration(labelText: 'reference'.tr()),
                  ),
                  gap,
                  TextFormField(
                    controller: _notes,
                    maxLines: 3,
                    decoration: InputDecoration(labelText: 'notes'.tr()),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.save_outlined),
                    label: Text((_saving ? 'saving' : 'save').tr()),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
