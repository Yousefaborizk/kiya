import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/access/app_access.dart';
import '../features/admin/models/app_user.dart';
import 'auth_provider.dart';

/// The signed-in user's row with the role, or null when signed out.
final currentProfileProvider = FutureProvider<AppUser?>((ref) async {
  final id = ref.watch(currentUserIdProvider);
  if (id == null) return null;
  final data = await Supabase.instance.client
      .from('users')
      .select(AppUser.columns)
      .eq('id', id)
      .maybeSingle();
  return data == null ? null : AppUser.fromJson(data);
});

/// Null while the profile loads, and for an account without a role.
final currentRoleProvider = Provider<String?>((ref) {
  final profile = ref.watch(currentProfileProvider).valueOrNull;
  return profile != null && profile.isActive ? profile.roleName : null;
});

final canProvider = Provider.family<bool, AppAction>(
  (ref, action) => canDo(ref.watch(currentRoleProvider), action),
);
