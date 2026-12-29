import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/app_user.dart';
import '../models/audit_entry.dart';

class AppRole {
  final String id;
  final String name;
  const AppRole(this.id, this.name);

  bool get isElevated => name == 'super_admin' || name == 'admin';
}

class AdminService {
  final SupabaseClient _client = Supabase.instance.client;

  // ── Users ──
  Future<List<AppUser>> getUsers() async {
    final data = await _client
        .from('users')
        .select(AppUser.columns)
        .order('full_name', ascending: true)
        .order('id');
    return data.map(AppUser.fromJson).toList();
  }

  /// Least powerful last, as shown in the pickers.
  static const roleOrder = [
    'super_admin',
    'admin',
    'manager',
    'accountant',
    'employee',
    'viewer',
  ];

  Future<List<AppRole>> getRoles() async {
    final data = await _client.from('roles').select('id, name');
    int rank(AppRole r) {
      final i = roleOrder.indexOf(r.name);
      return i < 0 ? roleOrder.length : i;
    }

    return data
        .map((e) => AppRole(e['id'] as String, e['name'] as String))
        .toList()
      ..sort((a, b) => rank(a).compareTo(rank(b)));
  }

  Future<void> updateUser(String id, Map<String, dynamic> updates) async {
    // Asking for the row back turns "nothing was allowed to change" into an error.
    await _client.from('users').update(updates).eq('id', id).select().single();
  }

  /// Accounts can only be made with the service key, so the server does it.
  Future<void> createUser(Map<String, dynamic> user) =>
      _call({'action': 'create', ...user});

  Future<void> resetPassword(String userId, String password) => _call(
      {'action': 'reset_password', 'user_id': userId, 'password': password});

  Future<void> _call(Map<String, dynamic> body) async {
    try {
      await _client.functions.invoke('admin-users', body: body);
    } on FunctionException catch (e) {
      final details = e.details;
      final code = details is Map ? details['error']?.toString() : null;
      throw AdminException(e.status == 404 && code == null
          ? 'needs_update'
          : code ?? 'server_error');
    }
  }

  // ── Settings ──
  Future<Map<String, String>> getSettings() async {
    final data = await _client.from('settings').select('key, value');
    return {
      for (final row in data)
        row['key'] as String: row['value'] as String? ?? '',
    };
  }

  Future<void> saveSettings(Map<String, String> values) async {
    final userId = _client.auth.currentUser?.id;
    await _client.from('settings').upsert([
      for (final e in values.entries)
        {'key': e.key, 'value': e.value, 'updated_by': userId},
    ], onConflict: 'key');
  }

  // ── Audit log ──
  Future<List<AuditEntry>> getAuditLog(
    int from,
    int to, {
    String? table,
    String? action,
    String? userId,
  }) async {
    var query = _client.from('audit_logs').select('*, users(full_name)');
    if (table != null) query = query.eq('table_name', table);
    if (action != null) query = query.eq('action', action);
    if (userId != null) query = query.eq('user_id', userId);
    final data = await query
        .order('created_at', ascending: false)
        .order('id')
        .range(from, to);
    return data.map(AuditEntry.fromJson).toList();
  }
}

/// [code] is a short reason from the server, translated as `admin_err_<code>`.
class AdminException implements Exception {
  final String code;
  const AdminException(this.code);

  @override
  String toString() => code;
}
