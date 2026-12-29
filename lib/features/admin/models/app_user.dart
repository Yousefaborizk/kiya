class AppUser {
  static const columns =
      'id, email, phone, full_name, avatar_url, role_id, department_id, '
      'branch_id, is_active, created_at, roles(name, display_name)';

  final String id;
  final String? email;
  final String? phone;
  final String fullName;
  final String? avatarUrl;
  final String? roleId;
  final String? roleName;
  final String? departmentId;
  final String? branchId;
  final bool isActive;
  final DateTime? createdAt;

  const AppUser({
    required this.id,
    this.email,
    this.phone,
    required this.fullName,
    this.avatarUrl,
    this.roleId,
    this.roleName,
    this.departmentId,
    this.branchId,
    this.isActive = true,
    this.createdAt,
  });

  factory AppUser.fromJson(Map<String, dynamic> json) => AppUser(
        id: json['id'] as String,
        email: json['email'] as String?,
        phone: json['phone'] as String?,
        fullName: json['full_name'] as String? ?? '',
        avatarUrl: json['avatar_url'] as String?,
        roleId: json['role_id'] as String?,
        roleName: (json['roles'] as Map<String, dynamic>?)?['name'] as String?,
        departmentId: json['department_id'] as String?,
        branchId: json['branch_id'] as String?,
        isActive: json['is_active'] as bool? ?? true,
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
      );

  String get initial => fullName.trim().isEmpty
      ? '?'
      : fullName.trim().substring(0, 1).toUpperCase();
}
