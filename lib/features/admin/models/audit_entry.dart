class AuditEntry {
  final String id;
  final String action;
  final String table;
  final String? userName;
  final Map<String, dynamic> before;
  final Map<String, dynamic> after;
  final DateTime createdAt;

  const AuditEntry({
    required this.id,
    required this.action,
    required this.table,
    this.userName,
    required this.before,
    required this.after,
    required this.createdAt,
  });

  factory AuditEntry.fromJson(Map<String, dynamic> json) => AuditEntry(
        id: json['id'] as String,
        action: json['action'] as String,
        table: json['table_name'] as String,
        userName:
            (json['users'] as Map<String, dynamic>?)?['full_name'] as String?,
        before: (json['old_data'] as Map<String, dynamic>?) ?? const {},
        after: (json['new_data'] as Map<String, dynamic>?) ?? const {},
        createdAt: DateTime.parse(json['created_at'] as String),
      );

  static const _nameFields = [
    'invoice_number',
    'entry_number',
    'full_name',
    'name',
    'title',
    'description',
    'key',
  ];

  /// What the changed record is called, when the log holds it.
  String? get recordName {
    for (final field in _nameFields) {
      final value = after[field] ?? before[field];
      if (value is String && value.isNotEmpty) return value;
    }
    return null;
  }

  static const _hidden = {'id', 'created_at', 'updated_at'};

  /// Columns worth showing: ids of other records say nothing to a reader.
  List<String> get fields => {...before.keys, ...after.keys}
      .where((k) =>
          !_hidden.contains(k) && !k.endsWith('_id') && !k.endsWith('_by'))
      .where((k) => before[k] != null || after[k] != null)
      .toList();
}
