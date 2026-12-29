import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../widgets/employee_form_fields.dart';
import '../models/crm_models.dart';
import '../providers/crm_providers.dart';
import '../utils/crm_ui.dart';
import 'customer_picker.dart';
import 'deal_form_dialog.dart';

/// Adds a task, or edits [task].
Future<void> showTaskForm(
  BuildContext context, {
  CrmTask? task,
  String? customerId,
  String? customerName,
  String? dealId,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _TaskForm(
        task: task,
        customerId: customerId,
        customerName: customerName,
        dealId: dealId,
      ),
    );

class _TaskForm extends ConsumerStatefulWidget {
  final CrmTask? task;
  final String? customerId;
  final String? customerName;
  final String? dealId;

  const _TaskForm({this.task, this.customerId, this.customerName, this.dealId});

  @override
  ConsumerState<_TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends ConsumerState<_TaskForm> {
  /// 0 stands for "no reminder"; -1 for "at the due time".
  static const _reminders = [0, -1, 15, 30, 60, 1440];

  final _formKey = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.task?.title);
  late final _notes = TextEditingController(text: widget.task?.notes);
  late String _type = widget.task?.type ?? 'follow_up';
  late String _priority = widget.task?.priority ?? 'normal';
  late DateTime _dueAt = widget.task?.dueAt ?? _tomorrowMorning();
  late int _reminder = widget.task == null
      ? 30
      : switch (widget.task!.remindMinutes) {
          null => 0,
          0 => -1,
          final m => m
        };
  late String? _assignedTo = widget.task == null
      ? ref.read(crmServiceProvider).userId
      : widget.task!.assignedTo;
  late String? _customerId = widget.task?.customerId ?? widget.customerId;
  bool _saving = false;

  static DateTime _tomorrowMorning() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + 1, 10);
  }

  bool get _fixedCustomer =>
      widget.customerId != null ||
      widget.dealId != null ||
      widget.task?.dealId != null;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _dueAt,
      firstDate: _dueAt.isBefore(now) ? _dueAt : now,
      lastDate: DateTime(now.year + 3),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
        context: context, initialTime: TimeOfDay.fromDateTime(_dueAt));
    if (time == null) return;
    setState(() => _dueAt =
        DateTime(day.year, day.month, day.day, time.hour, time.minute));
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final ok = await tryCrm(
      context,
      () => ref.read(crmServiceProvider).saveTask(widget.task?.id, {
        'title': _title.text.trim(),
        'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        'type': _type,
        'priority': _priority,
        'due_at': _dueAt.toUtc().toIso8601String(),
        'remind_minutes': switch (_reminder) {
          0 => null,
          -1 => 0,
          final m => m
        },
        'assigned_to': _assignedTo,
        'customer_id': _customerId,
        'deal_id': widget.task?.dealId ?? widget.dealId,
      }),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    refreshCrm(ref);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final team = ref.watch(crmTeamProvider).valueOrNull ?? const [];
    final customerName = widget.customerName ?? widget.task?.customerName;
    return AlertDialog(
      title:
          Text((widget.task == null ? 'crm_new_task' : 'crm_edit_task').tr()),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final type in CrmTask.types)
                      ChoiceChip(
                        avatar: Icon(taskIcon(type), size: 16),
                        showCheckmark: false,
                        label: Text('crm_task_$type'.tr()),
                        selected: _type == type,
                        onSelected: (_) => setState(() => _type = type),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                LabeledField(
                  label: 'crm_task_title'.tr(),
                  child: TextFormField(
                    controller: _title,
                    autofocus: true,
                    decoration:
                        InputDecoration(hintText: 'crm_task_title_hint'.tr()),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'required'.tr() : null,
                  ),
                ),
                if (_fixedCustomer) ...[
                  if (customerName != null)
                    LabeledField(
                        label: 'customer'.tr(), child: Text(customerName)),
                ] else
                  LabeledField(
                    label: 'crm_customer_optional'.tr(),
                    child: CustomerPicker(
                      initialName: customerName,
                      onChanged: (c) => _customerId = c?.id,
                      // A half-typed name must not be dropped silently.
                      validator: (text) {
                        final typed = (text ?? '').trim();
                        return typed.isNotEmpty && _customerId == null
                            ? 'crm_pick_customer_required'.tr()
                            : null;
                      },
                    ),
                  ),
                LabeledField(
                  label: 'crm_due'.tr(),
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.event_outlined, size: 18),
                    label: Text(formatDayTime(_dueAt)),
                    onPressed: _pickDue,
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: LabeledField(
                        label: 'crm_reminder'.tr(),
                        child: DropdownButtonFormField<int>(
                          initialValue: _reminder,
                          isExpanded: true,
                          items: [
                            for (final m in {..._reminders, _reminder})
                              DropdownMenuItem(
                                  value: m, child: Text(_reminderLabel(m))),
                          ],
                          onChanged: (v) => _reminder = v ?? _reminder,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: LabeledField(
                        label: 'crm_priority'.tr(),
                        child: DropdownButtonFormField<String>(
                          initialValue: _priority,
                          isExpanded: true,
                          items: [
                            for (final p in CrmTask.priorities)
                              DropdownMenuItem(
                                  value: p,
                                  child: Text('crm_priority_$p'.tr())),
                          ],
                          onChanged: (v) => _priority = v ?? _priority,
                        ),
                      ),
                    ),
                  ],
                ),
                LabeledField(
                  label: 'crm_assignee'.tr(),
                  child: MemberDropdown(
                    team: team,
                    value: _assignedTo,
                    onChanged: (v) => _assignedTo = v,
                  ),
                ),
                LabeledField(
                  label: 'notes'.tr(),
                  child: TextFormField(controller: _notes, maxLines: 2),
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

  String _reminderLabel(int minutes) => switch (minutes) {
        0 => 'crm_remind_none'.tr(),
        -1 => 'crm_remind_on_time'.tr(),
        60 => 'crm_remind_hour'.tr(),
        1440 => 'crm_remind_day'.tr(),
        _ => 'crm_remind_minutes'.tr(args: ['$minutes']),
      };
}
