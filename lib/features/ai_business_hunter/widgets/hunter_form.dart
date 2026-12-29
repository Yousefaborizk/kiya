import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../models/hunter_models.dart';
import '../providers/hunter_providers.dart';
import 'hunter_job_view.dart';

const hunterCustomerTypes = ['importer', 'retailer', 'contractor', 'end_user'];

/// Starts a new search. [template] fills it from an earlier one.
class HunterForm extends ConsumerStatefulWidget {
  final HunterJob? template;
  final ValueChanged<String> onStarted;

  const HunterForm({super.key, this.template, required this.onStarted});

  @override
  ConsumerState<HunterForm> createState() => _HunterFormState();
}

class _HunterFormState extends ConsumerState<HunterForm> {
  final _formKey = GlobalKey<FormState>();
  late final _industry = TextEditingController(text: widget.template?.industry);
  late final _products =
      TextEditingController(text: widget.template?.products.join('، '));
  late final _countries =
      TextEditingController(text: widget.template?.targetCountries.join('، '));
  late final _notes = TextEditingController(text: widget.template?.notes);
  late final _types = {...?widget.template?.customerTypes};
  bool _starting = false;

  @override
  void dispose() {
    for (final c in [_industry, _products, _countries, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _start() async {
    if (_starting || !_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _starting = true);
    String? id;
    await tryHunter(context, () async {
      id = await ref.read(hunterRepoProvider).startHunt(
            industry: _industry.text,
            products: splitList(_products.text),
            countries: splitList(_countries.text),
            notes: _notes.text,
            customerTypes: _types.toList(),
            language: context.locale.languageCode,
          );
    });
    if (!mounted) return;
    setState(() => _starting = false);
    if (id != null) widget.onStarted(id!);
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.radar, color: AppColors.secondary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('hunter_start_new'.tr(),
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _field(_products, 'products', Icons.inventory_2_outlined,
                    (v) => splitList(v).isNotEmpty),
                _field(_countries, 'countries', Icons.public,
                    (v) => splitList(v).isNotEmpty),
                _field(_industry, 'industry', Icons.factory_outlined,
                    (v) => v.trim().length >= 3,
                    helper: false),
                Text('hunter_customer_types'.tr(),
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final type in hunterCustomerTypes)
                      FilterChip(
                        label: Text('hunter_type_$type'.tr()),
                        labelStyle: hunterChipText(context),
                        selected: _types.contains(type),
                        onSelected: (on) => setState(
                            () => on ? _types.add(type) : _types.remove(type)),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _notes,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 1000,
                  decoration: InputDecoration(
                    labelText: 'hunter_notes_label'.tr(),
                    hintText: 'hunter_notes_hint'.tr(),
                    helperText: 'hunter_notes_helper'.tr(),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: _starting ? null : _start,
                  icon: _starting
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.rocket_launch),
                  label: Text('hunter_start_button'.tr()),
                  style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16)),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _field(TextEditingController controller, String name, IconData icon,
          bool Function(String) valid,
          {bool helper = true}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextFormField(
          controller: controller,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: 'hunter_${name}_label'.tr(),
            hintText: 'hunter_${name}_hint'.tr(),
            helperText: helper ? 'hunter_${name}_helper'.tr() : null,
            prefixIcon: Icon(icon),
          ),
          validator: (v) => valid(v ?? '') ? null : 'hunter_err_$name'.tr(),
        ),
      );
}
