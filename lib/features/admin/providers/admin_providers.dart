import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/paging/paged_notifier.dart';
import '../../../providers/auth_provider.dart';
import '../data/admin_service.dart';
import '../models/app_user.dart';
import '../models/audit_entry.dart';

final adminServiceProvider = Provider<AdminService>((ref) => AdminService());

final usersListProvider = FutureProvider.autoDispose<List<AppUser>>(
    (ref) => ref.watch(adminServiceProvider).getUsers());

final rolesListProvider = FutureProvider.autoDispose<List<AppRole>>(
    (ref) => ref.watch(adminServiceProvider).getRoles());

// ── Settings ──
final settingsProvider = FutureProvider<Map<String, String>>((ref) async {
  if (ref.watch(currentUserIdProvider) == null) return const {};
  return ref.watch(adminServiceProvider).getSettings();
});

const defaultCompanyName = 'KIYA LIGHTING';

/// The value the database was first filled with, which nobody chose.
const _seedCompanyName = 'SI EXPORTER';

final companyNameProvider = Provider<String>((ref) {
  final name =
      ref.watch(settingsProvider).valueOrNull?['company_name']?.trim() ?? '';
  return name.isEmpty || name == _seedCompanyName ? defaultCompanyName : name;
});

// ── Audit log ──
class AuditFilter {
  final String? table;
  final String? action;
  const AuditFilter({this.table, this.action});
}

final auditFilterProvider =
    StateProvider.autoDispose<AuditFilter>((ref) => const AuditFilter());

class AuditLogNotifier extends PagedNotifier<AuditEntry> {
  @override
  Future<List<AuditEntry>> Function(int, int) setup() {
    final filter = ref.watch(auditFilterProvider);
    final service = ref.watch(adminServiceProvider);
    return (from, to) => service.getAuditLog(from, to,
        table: filter.table, action: filter.action);
  }
}

final auditLogProvider =
    AsyncNotifierProvider.autoDispose<AuditLogNotifier, List<AuditEntry>>(
        AuditLogNotifier.new);
