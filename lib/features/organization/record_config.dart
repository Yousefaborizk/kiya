import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/access/app_access.dart';

enum RecordFieldType { text, multiline, phone, branch }

class RecordField {
  final String column;
  final String labelKey;
  final RecordFieldType type;
  final bool isRequired;

  const RecordField(
    this.column,
    this.labelKey, {
    this.type = RecordFieldType.text,
    this.isRequired = false,
  });
}

/// A small table that is managed as a list of names: departments, branches and
/// product categories. All of them have `name` and `is_active`.
class RecordConfig {
  final String table;
  final String route;
  final String titleKey;
  final String addKey;
  final IconData icon;
  final AppAction editAction;
  final List<RecordField> fields;

  const RecordConfig({
    required this.table,
    required this.route,
    required this.titleKey,
    required this.addKey,
    required this.icon,
    required this.editAction,
    required this.fields,
  });
}

const departmentsConfig = RecordConfig(
  table: 'departments',
  route: '/departments',
  titleKey: 'nav_departments',
  addKey: 'department_add',
  icon: Icons.account_tree_outlined,
  editAction: AppAction.manageOrganization,
  fields: [
    RecordField('name', 'field_name', isRequired: true),
    RecordField('branch_id', 'field_branch', type: RecordFieldType.branch),
    RecordField('description', 'description', type: RecordFieldType.multiline),
  ],
);

const branchesConfig = RecordConfig(
  table: 'branches',
  route: '/branches',
  titleKey: 'nav_branches',
  addKey: 'branch_add',
  icon: Icons.store_outlined,
  editAction: AppAction.manageOrganization,
  fields: [
    RecordField('name', 'field_name', isRequired: true),
    RecordField('phone', 'phone', type: RecordFieldType.phone),
    RecordField('address', 'address', type: RecordFieldType.multiline),
  ],
);

const categoriesConfig = RecordConfig(
  table: 'product_categories',
  route: '/products/categories',
  titleKey: 'nav_categories',
  addKey: 'category_add',
  icon: Icons.category_outlined,
  editAction: AppAction.editCategories,
  fields: [
    RecordField('name', 'field_name', isRequired: true),
    RecordField('name_en', 'field_name_en'),
    RecordField('name_zh', 'field_name_zh'),
    RecordField('description', 'description', type: RecordFieldType.multiline),
  ],
);

/// Every row of one of these tables, the inactive ones last.
final recordsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, table) async {
  return Supabase.instance.client
      .from(table)
      .select()
      .order('is_active', ascending: false)
      .order('name', ascending: true);
});

Future<void> saveRecord(
  String table,
  String? id,
  Map<String, dynamic> values,
) async {
  final query = Supabase.instance.client.from(table);
  if (id == null) {
    await query.insert(values);
  } else {
    await query.update(values).eq('id', id).select().single();
  }
}
