import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/storage_files.dart';
import '../../../providers/current_role_provider.dart';
import '../../../widgets/shared/page_parts.dart';
import '../../admin/models/app_user.dart';
import '../../admin/screens/user_form_screen.dart';

/// The signed-in user's own details, picture and password.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppPage(
      route: '/profile',
      title: 'nav_profile'.tr(),
      body: AsyncBody(
        value: ref.watch(currentProfileProvider),
        onRetry: () => ref.invalidate(currentProfileProvider),
        builder: (user) => user == null
            ? Center(child: Text('no_data'.tr()))
            : PageColumn(
                maxWidth: 640,
                children: [
                  _DetailsCard(key: ValueKey(user.id), user: user),
                  const _PasswordCard(),
                ],
              ),
      ),
    );
  }
}

class _DetailsCard extends ConsumerStatefulWidget {
  final AppUser user;
  const _DetailsCard({super.key, required this.user});

  @override
  ConsumerState<_DetailsCard> createState() => _DetailsCardState();
}

class _DetailsCardState extends ConsumerState<_DetailsCard> {
  late final _name = TextEditingController(text: widget.user.fullName);
  late final _phone = TextEditingController(text: widget.user.phone);
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() task) async {
    setState(() => _busy = true);
    try {
      await task();
      ref.invalidate(currentProfileProvider);
      if (mounted) showMessage(context, 'saved'.tr());
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _update(Map<String, dynamic> values) => Supabase.instance.client
      .from('users')
      .update(values)
      .eq('id', widget.user.id)
      .select()
      .single();

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      showMessage(context, 'enter_full_name'.tr(), isError: true);
      return;
    }
    final phone = _phone.text.trim();
    await _run(() => _update({
          'full_name': _name.text.trim(),
          'phone': phone.isEmpty ? null : phone,
        }));
  }

  Future<void> _changePhoto() async {
    final file = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 512, imageQuality: 85);
    if (file == null) return;
    await _run(() async {
      final url = await uploadPublicImage('avatars', widget.user.id, file);
      await _update({'avatar_url': url});
      // Only after the new picture is saved, so a failure keeps the old one.
      await removePublicImage('avatars', widget.user.avatarUrl);
    });
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    return SectionCard(
      title: 'personal_info'.tr(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              UserAvatar(initial: u.initial, url: u.avatarUrl, radius: 36),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(u.email ?? '',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    StatusChip(
                      label: u.roleName == null
                          ? 'user_no_role'.tr()
                          : 'role_${u.roleName}'.tr(),
                      color: u.roleName == null
                          ? AppColors.warning
                          : AppColors.info,
                    ),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _busy ? null : _changePhoto,
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: Text('change_photo'.tr()),
              ),
            ],
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _name,
            decoration: InputDecoration(labelText: 'full_name'.tr()),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: InputDecoration(labelText: 'phone'.tr()),
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: _busy ? null : _save,
            child: Text((_busy ? 'saving' : 'save').tr()),
          ),
        ],
      ),
    );
  }
}

class _PasswordCard extends StatefulWidget {
  const _PasswordCard();

  @override
  State<_PasswordCard> createState() => _PasswordCardState();
}

class _PasswordCardState extends State<_PasswordCard> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _current.dispose();
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final auth = Supabase.instance.client.auth;
    try {
      // Someone who finds the app open must not be able to take the account.
      await auth.signInWithPassword(
          email: auth.currentUser!.email, password: _current.text);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(
          context,
          e.code == 'invalid_credentials'
              ? 'password_current_wrong'.tr()
              : errorText(e),
          isError: true);
      return;
    }
    try {
      await auth.updateUser(UserAttributes(password: _password.text));
      for (final c in [_current, _password, _repeat]) {
        c.clear();
      }
      if (mounted) showMessage(context, 'password_changed'.tr());
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(
    TextEditingController controller,
    String labelKey,
    String? Function(String?) validator,
  ) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextFormField(
          controller: controller,
          obscureText: true,
          decoration: InputDecoration(labelText: labelKey.tr()),
          validator: validator,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'password_change'.tr(),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _field(_current, 'password_current',
                (v) => (v ?? '').isEmpty ? 'required'.tr() : null),
            _field(_password, 'password_new', validatePassword),
            _field(_repeat, 'password_repeat',
                (v) => v == _password.text ? null : 'password_mismatch'.tr()),
            OutlinedButton(
              onPressed: _saving ? null : _save,
              child: Text((_saving ? 'saving' : 'password_change').tr()),
            ),
          ],
        ),
      ),
    );
  }
}
