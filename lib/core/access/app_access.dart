/// What each role may open and do in the interface.
///
/// The database enforces the same rules with its own policies. This only keeps
/// people away from screens and buttons that would fail for them.
library;

const _finance = {'admin', 'manager', 'accountant'};
const _admins = {'admin'};
const _staff = {'admin', 'manager', 'accountant', 'employee', 'viewer'};

enum AppAction {
  manageUsers({'admin'}),
  manageOrganization({'admin'}),
  editCompanySettings({}),
  manageEmployees({'admin'}),
  viewSalaries({'admin', 'accountant'}),
  viewEmployeeDocuments({'admin', 'manager'}),
  editProducts({'admin', 'manager', 'employee'}),
  deactivateProducts({'admin', 'manager', 'employee'}),
  editCategories({'admin', 'manager'}),
  editWarehouses({'admin', 'manager'}),
  moveStock({'admin', 'manager', 'employee'}),
  editCustomers({'admin', 'manager', 'accountant', 'employee'}),
  createInvoices({'admin', 'manager', 'accountant', 'employee'}),
  cancelInvoices({'admin', 'manager', 'accountant'}),
  recordPayments({'admin', 'manager', 'accountant', 'employee'}),
  createExpenses({'admin', 'manager', 'accountant'}),
  editExpenses({'admin', 'accountant'}),
  editJournal({'admin', 'accountant'}),
  viewFinance({'admin', 'manager', 'accountant'});

  const AppAction(this.roles);

  /// Roles allowed besides the super admin, who may do everything.
  final Set<String> roles;
}

/// Checked in order, so a longer path comes before the path it starts with.
const _routeRoles = <String, Set<String>>{
  '/profile': {..._staff, ''},
  '/settings': {..._staff, ''},
  '/notifications': {..._staff, ''},
  '/users': _admins,
  '/roles': _admins,
  '/audit-logs': _admins,
  '/departments': {'admin', 'manager'},
  '/branches': {'admin', 'manager'},
  '/job-titles': {'admin', 'manager'},
  '/employees/new': _admins,
  '/employees': _finance,
  '/accounting/journal/new': {'admin', 'accountant'},
  '/accounting': _finance,
  '/expenses': _finance,
  '/whatsapp-admin': {'admin', 'manager'},
};

/// [role] is null when an admin has not given the account a role yet.
bool canDo(String? role, AppAction action) =>
    role == 'super_admin' || action.roles.contains(role);

bool canOpen(String? role, String path) {
  if (role == 'super_admin') return true;
  for (final entry in _routeRoles.entries) {
    if (path == entry.key || path.startsWith('${entry.key}/')) {
      return entry.value.contains(role ?? '');
    }
  }
  return role != null;
}
