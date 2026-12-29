import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sales/models/customer_model.dart';
import '../../sales/providers/sales_provider.dart';

/// Type a name, a code or a phone number to choose a customer.
class CustomerPicker extends ConsumerWidget {
  final String? initialName;
  final ValueChanged<CustomerModel?> onChanged;
  final String? Function(String?)? validator;

  const CustomerPicker({
    super.key,
    this.initialName,
    required this.onChanged,
    this.validator,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customers = (ref.watch(allCustomersProvider).valueOrNull ?? const [])
        .where((c) => c.isActive)
        .toList();

    return LayoutBuilder(
      builder: (context, box) => Autocomplete<CustomerModel>(
        initialValue: TextEditingValue(text: initialName ?? ''),
        displayStringForOption: (c) => c.name,
        optionsBuilder: (value) {
          final q = value.text.trim().toLowerCase();
          return customers
              .where((c) =>
                  q.isEmpty ||
                  c.name.toLowerCase().contains(q) ||
                  (c.customerCode ?? '').toLowerCase().contains(q) ||
                  (c.phone ?? '').contains(q))
              .take(30);
        },
        onSelected: onChanged,
        fieldViewBuilder: (context, controller, focus, onSubmitted) =>
            TextFormField(
          controller: controller,
          focusNode: focus,
          onFieldSubmitted: (_) => onSubmitted(),
          validator: validator,
          decoration: InputDecoration(
            hintText: 'crm_pick_customer'.tr(),
            prefixIcon: const Icon(Icons.person_search_outlined),
          ),
          // Typing after a choice cancels it until another one is made.
          onChanged: (_) => onChanged(null),
        ),
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: AlignmentDirectional.topStart,
          child: Material(
            elevation: 6,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints:
                  BoxConstraints(maxHeight: 240, maxWidth: box.maxWidth),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  for (final c in options)
                    ListTile(
                      dense: true,
                      title: Text(c.name),
                      subtitle: Text([c.customerCode, c.phone]
                          .where((s) => s != null && s.isNotEmpty)
                          .join('  •  ')),
                      onTap: () => onSelected(c),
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
