import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/access/app_access.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/utils/formatters.dart';
import '../../../providers/current_role_provider.dart';
import '../../../providers/theme_provider.dart';
import '../../../widgets/shared/app_bar_actions.dart';
import '../../../widgets/shared/page_parts.dart';
import '../providers/admin_providers.dart';

/// Appearance for everyone, and the company's details for the general manager.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = ref.watch(canProvider(AppAction.editCompanySettings));
    final hasRole = ref.watch(currentRoleProvider) != null;

    return AppPage(
      route: '/settings',
      title: 'nav_settings'.tr(),
      body: PageColumn(
        maxWidth: 720,
        children: [
          SectionCard(
            title: 'settings_appearance'.tr(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('language'.tr()),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: [
                    for (final l in appLanguages.entries)
                      ButtonSegment(value: l.key, label: Text(l.value)),
                  ],
                  selected: {context.locale.languageCode},
                  onSelectionChanged: (v) =>
                      changeAppLanguage(context, ref, v.first),
                ),
                const SizedBox(height: 20),
                Text('settings_theme'.tr()),
                const SizedBox(height: 8),
                SegmentedButton<ThemeMode>(
                  segments: [
                    for (final m in ThemeMode.values)
                      ButtonSegment(
                          value: m, label: Text('theme_${m.name}'.tr())),
                  ],
                  selected: {ref.watch(themeModeProvider)},
                  onSelectionChanged: (v) =>
                      ref.read(themeModeProvider.notifier).setTheme(v.first),
                ),
              ],
            ),
          ),
          if (hasRole)
            ref.watch(settingsProvider).when(
                  data: (s) => _CompanyForm(settings: s, canEdit: canEdit),
                  loading: () => const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                  error: (e, _) => ErrorState(
                      error: e,
                      onRetry: () => ref.invalidate(settingsProvider)),
                ),
          Text(
            '${AppConstants.appName}  ${AppConstants.appVersion}',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _CompanyForm extends ConsumerStatefulWidget {
  final Map<String, String> settings;
  final bool canEdit;
  const _CompanyForm({required this.settings, required this.canEdit});

  @override
  ConsumerState<_CompanyForm> createState() => _CompanyFormState();
}

class _CompanyFormState extends ConsumerState<_CompanyForm> {
  static const _keys = [
    'company_name',
    'company_phone',
    'company_address',
    'company_tax_number',
    'tax_percentage',
  ];
  final _formKey = GlobalKey<FormState>();
  late final _controllers = {
    for (final k in _keys)
      k: TextEditingController(
          text: k == 'company_name'
              ? ref.read(companyNameProvider)
              : widget.settings[k]),
  };
  bool _saving = false;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ref.read(adminServiceProvider).saveSettings({
        for (final e in _controllers.entries) e.key: e.value.text.trim(),
      });
      ref.invalidate(settingsProvider);
      if (mounted) showMessage(context, 'saved'.tr());
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _validate(String key, String? value) {
    final text = (value ?? '').trim();
    if (key == 'company_name' && text.isEmpty) return 'required'.tr();
    if (key == 'tax_percentage' && text.isNotEmpty) {
      final tax = parseAmount(text);
      if (tax == null || tax < 0 || tax > 100) return 'invalid_amount'.tr();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'settings_company'.tr(),
      subtitle:
          (widget.canEdit ? 'settings_company_note' : 'settings_locked').tr(),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final e in _controllers.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: TextFormField(
                  controller: e.value,
                  readOnly: !widget.canEdit,
                  maxLines: e.key == 'company_address' ? 2 : 1,
                  keyboardType: switch (e.key) {
                    'company_phone' => TextInputType.phone,
                    'tax_percentage' =>
                      const TextInputType.numberWithOptions(decimal: true),
                    _ => null,
                  },
                  decoration: InputDecoration(
                    labelText: 'setting_${e.key}'.tr(),
                    helperText: e.key == 'tax_percentage'
                        ? 'setting_tax_hint'.tr()
                        : null,
                    suffixText: e.key == 'tax_percentage' ? '%' : null,
                  ),
                  validator: (v) => _validate(e.key, v),
                ),
              ),
            if (widget.canEdit)
              ElevatedButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text((_saving ? 'saving' : 'save').tr()),
              ),
          ],
        ),
      ),
    );
  }
}
