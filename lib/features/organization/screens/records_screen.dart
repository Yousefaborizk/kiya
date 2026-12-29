import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../providers/current_role_provider.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/shared/page_parts.dart';
import '../../products/providers/product_category_provider.dart';
import '../record_config.dart';

/// Lists, adds, edits and turns off the records of one [RecordConfig].
class RecordsScreen extends ConsumerWidget {
  final RecordConfig config;
  const RecordsScreen({super.key, required this.config});

  void _refresh(WidgetRef ref) {
    ref.invalidate(recordsProvider(config.table));
    if (config.table == categoriesConfig.table) {
      ref.invalidate(productCategoriesListProvider);
    }
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, [
    Map<String, dynamic>? record,
  ]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _RecordDialog(config: config, record: record),
    );
    if (saved != true) return;
    _refresh(ref);
    if (context.mounted) showMessage(context, 'saved'.tr());
  }

  Future<void> _setActive(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> record,
    bool active,
  ) async {
    if (!active) {
      final confirmed = await confirmAction(
        context,
        title: 'deactivate'.tr(),
        message: 'deactivate_confirm'.tr(args: [record['name'] as String]),
        action: 'deactivate'.tr(),
      );
      if (!confirmed) return;
    }
    try {
      await saveRecord(
          config.table, record['id'] as String, {'is_active': active});
      _refresh(ref);
    } catch (e) {
      if (context.mounted) showMessage(context, errorText(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = ref.watch(canProvider(config.editAction));
    final branches = config.fields.any((f) => f.type == RecordFieldType.branch)
        ? {
            for (final b
                in ref.watch(recordsProvider('branches')).valueOrNull ?? [])
              b['id']: b['name'] as String,
          }
        : const <Object?, String>{};

    return AppPage(
      route: config.route,
      title: config.titleKey.tr(),
      fab: canEdit
          ? FloatingActionButton.extended(
              onPressed: () => _edit(context, ref),
              icon: const Icon(Icons.add),
              label: Text(config.addKey.tr()),
            )
          : null,
      body: AsyncBody(
        value: ref.watch(recordsProvider(config.table)),
        onRetry: () => _refresh(ref),
        builder: (records) {
          if (records.isEmpty) {
            return EmptyStateWidget(
              icon: config.icon,
              title: 'no_data'.tr(),
              actionLabel: canEdit ? config.addKey.tr() : null,
              onAction: canEdit ? () => _edit(context, ref) : null,
            );
          }
          return RefreshIndicator(
            onRefresh: () async => _refresh(ref),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              itemCount: records.length,
              itemBuilder: (context, i) {
                final r = records[i];
                final active = r['is_active'] as bool? ?? true;
                final details = [
                  branches[r['branch_id']],
                  r['phone'],
                  r['address'],
                  r['name_en'],
                  r['description'],
                ].whereType<String>().where((t) => t.isNotEmpty).join('  •  ');
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: Icon(config.icon, color: AppColors.secondary),
                    title: Text(r['name'] as String,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: details.isEmpty ? null : Text(details),
                    onTap: canEdit ? () => _edit(context, ref, r) : null,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (r['is_main'] == true)
                          StatusChip(
                              label: 'main_branch'.tr(), color: AppColors.info),
                        if (!active)
                          StatusChip(
                              label: 'inactive'.tr(), color: AppColors.error),
                        if (canEdit)
                          PopupMenuButton<String>(
                            onSelected: (v) => v == 'edit'
                                ? _edit(context, ref, r)
                                : _setActive(context, ref, r, !active),
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                  value: 'edit', child: Text('edit'.tr())),
                              if (r['is_main'] != true)
                                PopupMenuItem(
                                  value: 'toggle',
                                  child: Text(
                                      (active ? 'deactivate' : 'activate')
                                          .tr()),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _RecordDialog extends ConsumerStatefulWidget {
  final RecordConfig config;
  final Map<String, dynamic>? record;
  const _RecordDialog({required this.config, this.record});

  @override
  ConsumerState<_RecordDialog> createState() => _RecordDialogState();
}

class _RecordDialogState extends ConsumerState<_RecordDialog> {
  final _formKey = GlobalKey<FormState>();
  late final Map<String, String?> _values = {
    for (final f in widget.config.fields)
      f.column: widget.record?[f.column] as String?,
  };
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    _formKey.currentState!.save();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await saveRecord(
          widget.config.table, widget.record?['id'] as String?, _values);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorText(e);
        });
      }
    }
  }

  Widget _field(RecordField f) {
    if (f.type == RecordFieldType.branch) {
      final branches = (ref.watch(recordsProvider('branches')).valueOrNull ??
              const [])
          .where((b) => b['is_active'] == true || b['id'] == _values[f.column])
          .toList();
      final known = branches.any((b) => b['id'] == _values[f.column]);
      return DropdownButtonFormField<String?>(
        key: ValueKey(branches.length),
        initialValue: known ? _values[f.column] : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: f.labelKey.tr()),
        items: [
          DropdownMenuItem(value: null, child: Text('none'.tr())),
          for (final b in branches)
            DropdownMenuItem(
                value: b['id'] as String, child: Text(b['name'] as String)),
        ],
        onChanged: (v) => _values[f.column] = v,
      );
    }
    return TextFormField(
      initialValue: _values[f.column],
      autofocus: f.column == 'name',
      maxLines: f.type == RecordFieldType.multiline ? 3 : 1,
      keyboardType:
          f.type == RecordFieldType.phone ? TextInputType.phone : null,
      decoration: InputDecoration(
          labelText: '${f.labelKey.tr()}${f.isRequired ? ' *' : ''}'),
      validator: (v) =>
          f.isRequired && (v ?? '').trim().isEmpty ? 'required'.tr() : null,
      onSaved: (v) {
        final text = (v ?? '').trim();
        _values[f.column] = text.isEmpty ? null : text;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text((widget.record == null ? widget.config.addKey : 'edit').tr()),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final f in widget.config.fields)
                  Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: _field(f)),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!,
                        style: const TextStyle(color: AppColors.error)),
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
          child: Text((_saving ? 'saving' : 'save').tr()),
        ),
      ],
    );
  }
}
