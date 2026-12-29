import 'dart:async';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../widgets/employee_form_fields.dart';
import '../models/crm_models.dart';
import '../providers/crm_providers.dart';
import '../utils/crm_ui.dart';

/// Turns [lead] into a new customer or links it to an existing one.
/// Returns the customer's id, or null when the user backs out.
Future<String?> showConvertDialog(BuildContext context, CrmLead lead) async {
  final id = await showDialog<String>(
      context: context, builder: (_) => _ConvertDialog(lead: lead));
  if (id != null && context.mounted) {
    final router = GoRouter.of(context);
    showCrmMessage(
      context,
      'crm_converted'.tr(),
      action: SnackBarAction(
        label: 'crm_open_customer'.tr(),
        textColor: Colors.white,
        onPressed: () => router.push('/sales/customers/$id'),
      ),
    );
  }
  return id;
}

/// For the chat screens: shows the linked customer, or offers to add one.
///
/// ```dart
/// ConversationCustomerButton(
///   source: LeadSource.whatsapp, conversationId: id, name: name, phone: phone)
/// ```
class ConversationCustomerButton extends ConsumerWidget {
  final LeadSource source;
  final String conversationId;
  final String name;
  final String? phone;

  const ConversationCustomerButton({
    super.key,
    required this.source,
    required this.conversationId,
    required this.name,
    this.phone,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (source: source, id: conversationId);
    final linked = ref.watch(crmLinkedCustomerProvider(key));
    if (!linked.hasValue) return const SizedBox.shrink();
    if (linked.value case final customerId?) {
      return IconButton(
        icon: const Icon(Icons.person),
        tooltip: 'crm_open_customer'.tr(),
        onPressed: () => context.push('/sales/customers/$customerId'),
      );
    }
    if (!ref.watch(crmCanEditProvider)) return const SizedBox.shrink();
    return IconButton(
      icon: const Icon(Icons.person_add_alt_1),
      tooltip: 'crm_convert'.tr(),
      onPressed: () async {
        final id = await showConvertDialog(
          context,
          CrmLead(
            source: source,
            id: conversationId,
            name: name,
            phone: phone == null ? null : whatsAppNumber(phone!),
          ),
        );
        if (id != null) ref.invalidate(crmLinkedCustomerProvider(key));
      },
    );
  }
}

/// For a found company: a labelled button that converts it or opens its page.
class LeadCustomerButton extends ConsumerWidget {
  final CrmLead lead;
  final String? customerId;

  const LeadCustomerButton({super.key, required this.lead, this.customerId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = customerId;
    if (id == null && !ref.watch(crmCanEditProvider)) {
      return const SizedBox.shrink();
    }
    return TextButton.icon(
      onPressed: () => id == null
          ? showConvertDialog(context, lead)
          : context.push('/sales/customers/$id'),
      icon: Icon(id == null ? Icons.person_add_alt_1 : Icons.person, size: 14),
      label: Text((id == null ? 'crm_convert' : 'crm_open_customer').tr(),
          style: const TextStyle(fontSize: 11)),
    );
  }
}

class _ConvertDialog extends ConsumerStatefulWidget {
  final CrmLead lead;
  const _ConvertDialog({required this.lead});

  @override
  ConsumerState<_ConvertDialog> createState() => _ConvertDialogState();
}

class _ConvertDialogState extends ConsumerState<_ConvertDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.lead.name);
  late final _phone = TextEditingController(text: widget.lead.phone);
  late final _email = TextEditingController(text: widget.lead.email);
  late final _dealTitle = TextEditingController(text: widget.lead.name);
  final _dealValue = TextEditingController();
  String _currency = 'EGP';
  bool _withDeal = true;
  bool _saving = false;
  List<CustomerMatch> _matches = const [];
  Timer? _debounce;
  int _searchNo = 0;

  @override
  void initState() {
    super.initState();
    _findMatches();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in [_name, _phone, _email, _dealTitle, _dealValue]) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), _findMatches);
  }

  Future<void> _findMatches() async {
    final number = ++_searchNo;
    try {
      final found = await ref.read(crmServiceProvider).findCustomers(
            name: _name.text,
            phone: _phone.text,
            email: _email.text,
            website: widget.lead.website,
          );
      // Only the latest search counts.
      if (mounted && number == _searchNo) setState(() => _matches = found);
    } catch (e) {
      debugPrint('CRM MATCH ERROR: $e');
    }
  }

  Future<void> _submit({String? existingId}) async {
    if (existingId == null && !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    String? id;
    await tryCrm(context, () async {
      id = await ref.read(crmServiceProvider).convert(
            widget.lead.source,
            widget.lead.id,
            customerId: existingId,
            customer: {
              'name': _name.text.trim(),
              'phone': _phone.text.trim(),
              'email': _email.text.trim(),
              'website': widget.lead.website,
              'country': widget.lead.country,
              // A company's description is worth keeping; a chat preview is not.
              if (widget.lead.source == LeadSource.hunter)
                'notes': widget.lead.details,
            },
            deal: _withDeal
                ? {
                    'title': _dealTitle.text.trim(),
                    'value': double.tryParse(_dealValue.text) ?? 0,
                    'currency': _currency,
                  }
                : null,
          );
    });
    if (!mounted) return;
    setState(() => _saving = false);
    if (id == null) return;
    ref.invalidate(crmLeadsProvider);
    refreshCrm(ref);
    Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('crm_convert'.tr()),
        content: SizedBox(
          width: 460,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_matches.isNotEmpty) _matchesCard(context),
                  LabeledField(
                    label: 'customer_name'.tr(),
                    child: TextFormField(
                      controller: _name,
                      onChanged: _changed,
                      validator: (v) =>
                          (v ?? '').trim().isEmpty ? 'required'.tr() : null,
                    ),
                  ),
                  LabeledField(
                    label: 'phone'.tr(),
                    child: TextFormField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      textDirection: ui.TextDirection.ltr,
                      onChanged: _changed,
                    ),
                  ),
                  LabeledField(
                    label: 'email'.tr(),
                    child: TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textDirection: ui.TextDirection.ltr,
                      onChanged: _changed,
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _withDeal,
                    title: Text('crm_convert_with_deal'.tr()),
                    onChanged: (v) => setState(() => _withDeal = v ?? false),
                  ),
                  if (_withDeal) ...[
                    LabeledField(
                      label: 'crm_deal_title'.tr(),
                      child: TextFormField(controller: _dealTitle),
                    ),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: LabeledField(
                            label: 'crm_deal_value'.tr(),
                            child: TextFormField(
                              controller: _dealValue,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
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
                                for (final c in crmCurrencies)
                                  DropdownMenuItem(value: c, child: Text(c)),
                              ],
                              onChanged: (v) => _currency = v ?? _currency,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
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
            onPressed: _saving ? null : _submit,
            child: Text('crm_add_as_customer'.tr()),
          ),
        ],
      );

  Widget _matchesCard(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.warning.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('crm_possible_duplicates'.tr(),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            for (final m in _matches.take(3))
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(m.name),
                subtitle: Text([
                  if (m.code != null) m.code!,
                  'crm_match_${m.matchedOn}'.tr(),
                ].join('  •  ')),
                trailing: TextButton(
                  onPressed: _saving ? null : () => _submit(existingId: m.id),
                  child: Text('crm_link_to_this'.tr()),
                ),
              ),
          ],
        ),
      );
}
