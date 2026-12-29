import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/current_role_provider.dart';
import '../../../widgets/shared/page_parts.dart';
import '../../organization/record_config.dart';
import '../data/admin_service.dart';
import '../models/app_user.dart';
import '../providers/admin_providers.dart';

String adminErrorText(Object e) =>
    e is AdminException && trExists('admin_err_${e.code}')
        ? 'admin_err_${e.code}'.tr()
        : errorText(e);

String? validatePassword(String? v) =>
    (v ?? '').length < 8 ? 'password_short'.tr() : null;

/// Adds a staff account, or edits one.
class UserFormScreen extends ConsumerWidget {
  final String? userId;
  const UserFormScreen({super.key, this.userId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage(
      route: '/users',
      title: (userId == null ? 'user_add' : 'user_edit').tr(),
      body: userId == null
          ? const _UserForm()
          : AsyncBody(
              value: ref.watch(usersListProvider),
              onRetry: () => ref.invalidate(usersListProvider),
              builder: (users) {
                final user = users.where((u) => u.id == userId).firstOrNull;
                return user == null
                    ? Center(child: Text('no_data'.tr()))
                    : _UserForm(key: ValueKey(user.id), user: user);
              },
            ),
    );
  }
}

class _UserForm extends ConsumerStatefulWidget {
  final AppUser? user;
  const _UserForm({super.key, this.user});

  @override
  ConsumerState<_UserForm> createState() => _UserFormState();
}

class _UserFormState extends ConsumerState<_UserForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.user?.fullName);
  late final _phone = TextEditingController(text: widget.user?.phone);
  final _email = TextEditingController();
  final _password = TextEditingController();
  late String? _roleId = widget.user?.roleId;
  late String? _departmentId = widget.user?.departmentId;
  late String? _branchId = widget.user?.branchId;
  late bool _active = widget.user?.isActive ?? true;
  bool _inboxAccess = false;
  bool _hidePassword = true;
  bool _saving = false;

  bool get _isNew => widget.user == null;

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save({required bool canChangeAccess}) async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final service = ref.read(adminServiceProvider);
    final phone = _phone.text.trim();
    try {
      if (_isNew) {
        await service.createUser({
          'email': _email.text.trim(),
          'password': _password.text,
          'full_name': _name.text.trim(),
          'phone': phone,
          'role_id': _roleId,
          'department_id': _departmentId,
          'branch_id': _branchId,
          'inbox_access': _inboxAccess,
        });
      } else {
        await service.updateUser(widget.user!.id, {
          'full_name': _name.text.trim(),
          'phone': phone.isEmpty ? null : phone,
          'department_id': _departmentId,
          'branch_id': _branchId,
          if (canChangeAccess) 'role_id': _roleId,
          if (canChangeAccess) 'is_active': _active,
        });
      }
      ref.invalidate(usersListProvider);
      ref.invalidate(currentProfileProvider);
      if (!mounted) return;
      showMessage(context, 'saved'.tr());
      context.canPop() ? context.pop() : context.go('/users');
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, adminErrorText(e), isError: true);
    }
  }

  Future<void> _resetPassword() async {
    final done = await showDialog<bool>(
      context: context,
      builder: (_) => _PasswordDialog(user: widget.user!),
    );
    if (done == true && mounted) {
      showMessage(context, 'password_changed'.tr());
    }
  }

  Widget _recordPicker(
    String table,
    String labelKey,
    String? value,
    ValueChanged<String?> onChanged,
  ) {
    final rows = (ref.watch(recordsProvider(table)).valueOrNull ?? const [])
        .where((r) => r['is_active'] == true || r['id'] == value)
        .toList();
    return DropdownButtonFormField<String?>(
      key: ValueKey('$table-${rows.length}'),
      initialValue: rows.any((r) => r['id'] == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: labelKey.tr()),
      items: [
        DropdownMenuItem(value: null, child: Text('none'.tr())),
        for (final r in rows)
          DropdownMenuItem(
              value: r['id'] as String, child: Text(r['name'] as String)),
      ],
      onChanged: onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isSuperAdmin = ref.watch(currentRoleProvider) == 'super_admin';
    final isSelf = widget.user?.id == ref.watch(currentUserIdProvider);
    final roles = ref.watch(rolesListProvider).valueOrNull ?? const <AppRole>[];
    final targetElevated =
        roles.any((r) => r.id == widget.user?.roleId && r.isElevated);

    // The same limits as in the database: only the general manager changes
    // admins, and nobody changes their own role.
    final canEdit = isSuperAdmin || isSelf || !targetElevated;
    final canChangeAccess = canEdit && !isSelf;
    final selectable =
        roles.where((r) => isSuperAdmin || !r.isElevated || r.id == _roleId);
    const gap = SizedBox(height: 16);

    return Form(
      key: _formKey,
      child: PageColumn(
        maxWidth: 640,
        children: [
          if (!canEdit)
            _Notice(text: 'user_admin_locked'.tr())
          else if (isSelf)
            _Notice(text: 'user_self_locked'.tr()),
          SectionCard(
            title: 'basic_info'.tr(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _name,
                  enabled: canEdit,
                  decoration: InputDecoration(labelText: 'full_name'.tr()),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'required'.tr() : null,
                ),
                gap,
                if (_isNew) ...[
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(labelText: '${'email'.tr()} *'),
                    validator: (v) => RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                            .hasMatch((v ?? '').trim())
                        ? null
                        : 'invalid_email'.tr(),
                  ),
                  gap,
                  TextFormField(
                    controller: _password,
                    obscureText: _hidePassword,
                    autofillHints: const [AutofillHints.newPassword],
                    decoration: InputDecoration(
                      labelText: '${'user_first_password'.tr()} *',
                      helperText: 'user_first_password_hint'.tr(),
                      suffixIcon: IconButton(
                        icon: Icon(_hidePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined),
                        onPressed: () =>
                            setState(() => _hidePassword = !_hidePassword),
                      ),
                    ),
                    validator: validatePassword,
                  ),
                ] else
                  InputDecorator(
                    decoration: InputDecoration(labelText: 'email'.tr()),
                    child: Text(widget.user!.email ?? '-'),
                  ),
                gap,
                TextFormField(
                  controller: _phone,
                  enabled: canEdit,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(labelText: 'phone'.tr()),
                ),
              ],
            ),
          ),
          SectionCard(
            title: 'user_access'.tr(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  key: ValueKey('roles-${roles.length}'),
                  initialValue:
                      selectable.any((r) => r.id == _roleId) ? _roleId : null,
                  decoration:
                      InputDecoration(labelText: '${'user_role'.tr()} *'),
                  items: [
                    for (final r in selectable)
                      DropdownMenuItem(
                          value: r.id, child: Text('role_${r.name}'.tr())),
                  ],
                  validator: (v) =>
                      canChangeAccess && v == null ? 'required'.tr() : null,
                  onChanged: canChangeAccess ? (v) => _roleId = v : null,
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => context.push('/roles'),
                    child: Text('user_role_help'.tr()),
                  ),
                ),
                if (_isNew)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('user_inbox_access'.tr()),
                    subtitle: Text('user_inbox_access_hint'.tr()),
                    value: _inboxAccess,
                    onChanged: (v) => setState(() => _inboxAccess = v),
                  )
                else
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('user_active'.tr()),
                    subtitle: Text('user_active_hint'.tr()),
                    value: _active,
                    onChanged: canChangeAccess
                        ? (v) => setState(() => _active = v)
                        : null,
                  ),
                gap,
                _recordPicker('departments', 'department', _departmentId,
                    (v) => _departmentId = v),
                gap,
                _recordPicker('branches', 'field_branch', _branchId,
                    (v) => _branchId = v),
              ],
            ),
          ),
          if (canEdit)
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _saving
                        ? null
                        : () => _save(canChangeAccess: canChangeAccess),
                    icon: const Icon(Icons.save_outlined),
                    label: Text((_saving ? 'saving' : 'save').tr()),
                  ),
                ),
                if (!_isNew && !isSelf) ...[
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _resetPassword,
                    icon: const Icon(Icons.key_outlined, size: 18),
                    label: Text('password_reset'.tr()),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  final String text;
  const _Notice({required this.text});

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: const Icon(Icons.info_outline, color: AppColors.info),
          title: Text(text, style: const TextStyle(fontSize: 13)),
        ),
      );
}

class _PasswordDialog extends ConsumerStatefulWidget {
  final AppUser user;
  const _PasswordDialog({required this.user});

  @override
  ConsumerState<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends ConsumerState<_PasswordDialog> {
  final _password = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final invalid = validatePassword(_password.text);
    setState(() {
      _error = invalid;
      _saving = invalid == null;
    });
    if (invalid != null) return;
    try {
      await ref
          .read(adminServiceProvider)
          .resetPassword(widget.user.id, _password.text);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = adminErrorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('password_reset'.tr()),
        content: SizedBox(
          width: 400,
          child: TextField(
            controller: _password,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'password_new'.tr(),
              helperText:
                  'password_reset_hint'.tr(args: [widget.user.fullName]),
              helperMaxLines: 3,
              errorText: _error,
              errorMaxLines: 3,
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
