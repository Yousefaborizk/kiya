import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../widgets/employee_form_fields.dart';
import '../models/crm_models.dart';
import '../providers/crm_providers.dart';
import '../utils/crm_ui.dart';
import 'customer_picker.dart';

/// Adds a deal, or edits [deal].
Future<void> showDealForm(
  BuildContext context, {
  CrmDeal? deal,
  String? customerId,
  String? customerName,
  String? stageId,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _DealForm(
        deal: deal,
        customerId: customerId,
        customerName: customerName,
        stageId: stageId,
      ),
    );

class _DealForm extends ConsumerStatefulWidget {
  final CrmDeal? deal;
  final String? customerId;
  final String? customerName;
  final String? stageId;

  const _DealForm(
      {this.deal, this.customerId, this.customerName, this.stageId});

  @override
  ConsumerState<_DealForm> createState() => _DealFormState();
}

class _DealFormState extends ConsumerState<_DealForm> {
  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.deal?.title);
  late final _value = TextEditingController(
      text: widget.deal == null
          ? ''
          : NumberFormat('0.##', 'en').format(widget.deal!.value));
  late final _notes = TextEditingController(text: widget.deal?.notes);
  late String? _customerId = widget.deal?.customerId ?? widget.customerId;
  late String _currency = widget.deal?.currency ?? 'EGP';
  late String? _ownerId = widget.deal == null
      ? ref.read(crmServiceProvider).userId
      : widget.deal!.ownerId;
  late DateTime? _closeDate = widget.deal?.expectedCloseDate;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _value.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final service = ref.read(crmServiceProvider);
    final ok = await tryCrm(context, () async {
      var stageId = widget.deal?.stageId ?? widget.stageId;
      stageId ??= (await service.getStages()).firstWhere((s) => s.isOpen).id;
      await service.saveDeal(widget.deal?.id, {
        'title': _title.text.trim(),
        'customer_id': _customerId,
        'stage_id': stageId,
        'value': double.tryParse(_value.text) ?? 0,
        'currency': _currency,
        'expected_close_date': _closeDate == null
            ? null
            : DateFormat('yyyy-MM-dd', 'en').format(_closeDate!),
        'owner_id': _ownerId,
        'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      });
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    refreshCrm(ref);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final team = ref.watch(crmTeamProvider).valueOrNull ?? const [];
    return AlertDialog(
      title:
          Text((widget.deal == null ? 'crm_new_deal' : 'crm_edit_deal').tr()),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LabeledField(
                  label: 'crm_deal_title'.tr(),
                  child: TextFormField(
                    controller: _title,
                    autofocus: true,
                    decoration:
                        InputDecoration(hintText: 'crm_deal_title_hint'.tr()),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'required'.tr() : null,
                  ),
                ),
                if (widget.customerId == null)
                  LabeledField(
                    label: 'customer'.tr(),
                    child: CustomerPicker(
                      initialName: widget.deal?.customerName,
                      onChanged: (c) => _customerId = c?.id,
                      validator: (_) => _customerId == null
                          ? 'crm_pick_customer_required'.tr()
                          : null,
                    ),
                  )
                else
                  LabeledField(
                    label: 'customer'.tr(),
                    child: Text(widget.customerName ?? ''),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: LabeledField(
                        label: 'crm_deal_value'.tr(),
                        child: TextFormField(
                          controller: _value,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                                RegExp(r'^\d{0,12}\.?\d{0,2}')),
                          ],
                          decoration: const InputDecoration(hintText: '0'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: LabeledField(
                        label: 'currency'.tr(),
                        child: DropdownButtonFormField<String>(
                          initialValue: _currency,
                          isExpanded: true,
                          items: [
                            for (final c in {...crmCurrencies, _currency})
                              DropdownMenuItem(value: c, child: Text(c)),
                          ],
                          onChanged: (v) => _currency = v ?? _currency,
                        ),
                      ),
                    ),
                  ],
                ),
                LabeledField(
                  label: 'crm_expected_close'.tr(),
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(_closeDate == null
                        ? 'crm_choose_date'.tr()
                        : formatDay(_closeDate!)),
                    onPressed: () async {
                      final now = DateTime.now();
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _closeDate ?? now,
                        firstDate: DateTime(now.year - 2),
                        lastDate: DateTime(now.year + 5),
                      );
                      if (picked != null) setState(() => _closeDate = picked);
                    },
                  ),
                ),
                LabeledField(
                  label: 'crm_owner'.tr(),
                  child: MemberDropdown(
                    team: team,
                    value: _ownerId,
                    onChanged: (v) => _ownerId = v,
                  ),
                ),
                LabeledField(
                  label: 'notes'.tr(),
                  child: TextFormField(controller: _notes, maxLines: 3),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text('cancel'.tr()),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: Text('save'.tr()),
        ),
      ],
    );
  }
}

class MemberDropdown extends StatelessWidget {
  final List<CrmMember> team;
  final String? value;
  final ValueChanged<String?> onChanged;

  const MemberDropdown({
    super.key,
    required this.team,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final options = team.where((m) => m.canEdit || m.id == value).toList();
    return DropdownButtonFormField<String>(
      // Rebuilt once the names arrive, so the current person shows.
      key: ValueKey(options.length),
      initialValue: options.any((m) => m.id == value) ? value : null,
      isExpanded: true,
      decoration: const InputDecoration(prefixIcon: Icon(Icons.person_outline)),
      items: [
        for (final m in options)
          DropdownMenuItem(value: m.id, child: Text(m.name)),
      ],
      onChanged: onChanged,
    );
  }
}
