import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ═══════════════════════════════════════════════════════════
// EXISTING IMPORTS
// ═══════════════════════════════════════════════════════════
import '../../features/accounting/screens/chart_of_accounts_screen.dart';
import '../../features/accounting/screens/journal_entries_list_screen.dart';
import '../../features/accounting/screens/journal_entry_details_screen.dart';
import '../../features/accounting/screens/journal_entry_form_screen.dart';
import '../../features/accounting/screens/reports/balance_sheet_screen.dart';
import '../../features/accounting/screens/reports/income_statement_screen.dart';
import '../../features/accounting/screens/reports/trial_balance_screen.dart';
import '../../features/admin/screens/audit_log_screen.dart';
import '../../features/admin/screens/roles_screen.dart';
import '../../features/admin/screens/settings_screen.dart';
import '../../features/admin/screens/user_form_screen.dart';
import '../../features/admin/screens/users_screen.dart';
import '../../features/ai_assistant/screens/ai_assistant_screen.dart';
import '../../features/ai_business_hunter/screens/ai_business_hunter_screen.dart';
import '../../features/crm/crm_routes.dart';
import '../../features/finance/screens/expense_form_screen.dart';
import '../../features/finance/screens/expenses_screen.dart';
import '../../features/finance/screens/payments_screen.dart';
import '../../features/inventory/screens/inventory_stock_screen.dart';
import '../../features/inventory/screens/inventory_transaction_form_screen.dart';
import '../../features/inventory/screens/inventory_transactions_screen.dart';
import '../../features/inventory/screens/warehouses_screen.dart';
import '../../features/organization/record_config.dart';
import '../../features/organization/screens/records_screen.dart';
import '../../features/products/screens/product_details_screen.dart';
import '../../features/products/screens/product_form_screen.dart';
import '../../features/products/screens/products_list_screen.dart';
import '../../features/profile/screens/profile_screen.dart';
import '../../features/reports/screens/inventory/low_stock_screen.dart';
import '../../features/reports/screens/inventory/stock_movement_report_screen.dart';
import '../../features/reports/screens/inventory/stock_valuation_screen.dart';
import '../../features/reports/screens/receivables/ar_aging_screen.dart';
import '../../features/reports/screens/receivables/customer_statement_screen.dart';
import '../../features/reports/screens/reports_hub_screen.dart';
import '../../features/reports/screens/sales/invoice_register_screen.dart';
import '../../features/reports/screens/sales/sales_by_customer_screen.dart';
import '../../features/reports/screens/sales/sales_by_product_screen.dart';
import '../../features/sales/screens/customer_form_screen.dart';
import '../../features/sales/screens/customer_profile_screen.dart';
import '../../features/sales/screens/customers_screen.dart';
import '../../features/sales/screens/invoice_details_screen.dart';
import '../../features/sales/screens/invoice_form_screen.dart';
import '../../features/sales/screens/invoices_list_screen.dart';
import '../../screens/auth/login_screen.dart';
import '../../screens/auth/splash_screen.dart';
import '../../screens/dashboard/dashboard_screen.dart';
import '../../screens/employees/employee_documents_screen.dart';
import '../../screens/employees/employee_form_screen.dart';
import '../../screens/employees/employee_profile_screen.dart';
import '../../screens/employees/employees_list_screen.dart';
import '../../screens/employees/job_titles_screen.dart';

// ✅ Social Media Imports
import '../../features/social_media/screens/social_media_screen.dart';
import '../../features/social_media/screens/whatsapp_inbox_screen.dart';
import '../../features/social_media/screens/admin_dashboard_screen.dart';

// ✅ NEW: Notifications
import '../../features/notifications/screens/notifications_screen.dart';

// ✅ NEW: Facebook
import '../../features/facebook/screens/facebook_inbox_screen.dart';

// ✅ NEW: Activity Tracking
import '../../features/activity/screens/activity_dashboard_screen.dart';

// ═══════════════════════════════════════════════════════════
// SHARED
// ═══════════════════════════════════════════════════════════
import '../../widgets/shared/app_shell.dart';
import '../../widgets/shared/page_parts.dart';

// ═══════════════════════════════════════════════════════════
// ROUTER PROVIDER
// ═══════════════════════════════════════════════════════════
final routerProvider = Provider<GoRouter>((ref) {
  final authNotifier = ValueNotifier<AuthState>(
    AuthState(
      AuthChangeEvent.initialSession,
      Supabase.instance.client.auth.currentSession,
    ),
  );

  final authSubscription =
      Supabase.instance.client.auth.onAuthStateChange.listen((state) {
    authNotifier.value = state;
  });

  ref.onDispose(() {
    authSubscription.cancel();
    authNotifier.dispose();
  });

  return GoRouter(
    initialLocation: '/splash',
    debugLogDiagnostics: kDebugMode,
    refreshListenable: authNotifier,
    redirect: (context, state) {
      final session = Supabase.instance.client.auth.currentSession;
      final isLoggedIn = session != null;

      final location = state.matchedLocation;
      final isAuthRoute = location == '/login' || location == '/splash';

      if (!isLoggedIn && !isAuthRoute) {
        return '/login';
      }

      if (isLoggedIn && isAuthRoute) {
        return '/dashboard';
      }

      return null;
    },
    routes: [
      // ════════════════════════════════════════════
      // AUTH
      // ════════════════════════════════════════════
      GoRoute(
        path: '/splash',
        name: 'splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/login',
        name: 'login',
        builder: (context, state) => const LoginScreen(),
      ),

      // One shell around every signed-in screen: the menu keeps its place, and
      // the role is checked here for addresses typed or opened from a link.
      ShellRoute(
        builder: (context, state, child) => AppShell(
          currentRoute: state.uri.path,
          child: AccessGate(location: state.uri.path, child: child),
        ),
        routes: [
          // ════════════════════════════════════════════
          // DASHBOARD & ANALYTICS
          // ════════════════════════════════════════════
          GoRoute(
            path: '/dashboard',
            name: 'dashboard',
            builder: (context, state) => const DashboardScreen(),
          ),
          GoRoute(
            path: '/notifications',
            name: 'notifications',
            builder: (context, state) => const NotificationsScreen(),
          ),
          GoRoute(
            path: '/activity-dashboard',
            name: 'activity-dashboard',
            builder: (context, state) => const ActivityDashboardScreen(),
          ),

          // ════════════════════════════════════════════
          // PROFILE
          // ════════════════════════════════════════════
          GoRoute(
            path: '/profile',
            name: 'profile',
            builder: (context, state) => const ProfileScreen(),
          ),

          // ════════════════════════════════════════════
          // AI FEATURES
          // ════════════════════════════════════════════
          GoRoute(
            path: '/ai-business-hunter',
            name: 'ai-business-hunter',
            builder: (context, state) => const AiBusinessHunterScreen(),
          ),
          GoRoute(
            path: '/ai-assistant',
            name: 'ai-assistant',
            builder: (context, state) => const AiAssistantScreen(),
          ),

          // ════════════════════════════════════════════
          // EMPLOYEES
          // ════════════════════════════════════════════
          GoRoute(
            path: '/employees',
            name: 'employees',
            builder: (context, state) => const EmployeesListScreen(),
            routes: [
              GoRoute(
                path: 'new',
                name: 'employee-new',
                builder: (context, state) => const EmployeeFormScreen(),
              ),
              GoRoute(
                path: ':id/edit',
                name: 'employee-edit',
                builder: (context, state) => EmployeeFormScreen(
                  employeeId: state.pathParameters['id'],
                ),
              ),
              GoRoute(
                path: ':id',
                name: 'employee-details',
                builder: (context, state) => EmployeeProfileScreen(
                  employeeId: state.pathParameters['id']!,
                ),
              ),
              GoRoute(
                path: ':id/documents',
                name: 'employee-documents',
                builder: (context, state) => EmployeeDocumentsScreen(
                  employeeId: state.pathParameters['id']!,
                ),
              ),
              GoRoute(
                path: ':id/salaries',
                name: 'employee-salaries',
                builder: (context, state) => EmployeeProfileScreen(
                  employeeId: state.pathParameters['id']!,
                ),
              ),
            ],
          ),
          GoRoute(
            path: '/job-titles',
            name: 'job-titles',
            builder: (context, state) => const JobTitlesScreen(),
          ),

          // ════════════════════════════════════════════
          // DEPARTMENTS & BRANCHES
          // ════════════════════════════════════════════
          GoRoute(
            path: '/departments',
            name: 'departments',
            builder: (context, state) =>
                RecordsScreen(config: departmentsConfig),
            routes: [
              // Added and edited in a dialog on the list itself.
              GoRoute(
                path: 'new',
                name: 'department-new',
                redirect: (context, state) => '/departments',
              ),
              // Added and edited in a dialog on the list itself.
              GoRoute(
                path: ':id/edit',
                name: 'department-edit',
                redirect: (context, state) => '/departments',
              ),
            ],
          ),
          GoRoute(
            path: '/branches',
            name: 'branches',
            builder: (context, state) => RecordsScreen(config: branchesConfig),
            routes: [
              // Added and edited in a dialog on the list itself.
              GoRoute(
                path: 'new',
                name: 'branch-new',
                redirect: (context, state) => '/branches',
              ),
              // Added and edited in a dialog on the list itself.
              GoRoute(
                path: ':id/edit',
                name: 'branch-edit',
                redirect: (context, state) => '/branches',
              ),
            ],
          ),

          // ════════════════════════════════════════════
          // PRODUCTS
          // ════════════════════════════════════════════
          GoRoute(
            path: '/products',
            name: 'products',
            builder: (context, state) => const ProductsListScreen(),
            routes: [
              GoRoute(
                path: 'new',
                name: 'product-new',
                builder: (context, state) => const ProductFormScreen(),
              ),
              GoRoute(
                path: 'categories',
                name: 'product-categories',
                builder: (context, state) =>
                    RecordsScreen(config: categoriesConfig),
                routes: [
                  GoRoute(
                    path: 'new',
                    name: 'product-category-new',
                    redirect: (context, state) => '/products/categories',
                  ),
                  GoRoute(
                    path: ':id/edit',
                    name: 'product-category-edit',
                    redirect: (context, state) => '/products/categories',
                  ),
                ],
              ),
              GoRoute(
                path: ':id/edit',
                name: 'product-edit',
                builder: (context, state) => ProductFormScreen(
                  productId: state.pathParameters['id'],
                ),
              ),
              GoRoute(
                path: ':id',
                name: 'product-details',
                builder: (context, state) => ProductDetailsScreen(
                  productId: state.pathParameters['id']!,
                ),
              ),
            ],
          ),

          // ════════════════════════════════════════════
          // INVENTORY
          // ════════════════════════════════════════════
          GoRoute(
            path: '/inventory',
            name: 'inventory',
            builder: (context, state) => const WarehousesScreen(),
          ),
          GoRoute(
            path: '/inventory/stock',
            name: 'inventory-stock',
            builder: (context, state) => const InventoryStockScreen(),
          ),
          GoRoute(
            path: '/inventory/transactions',
            name: 'inventory-transactions',
            builder: (context, state) => const InventoryTransactionsScreen(),
          ),
          GoRoute(
            path: '/inventory/transactions/new',
            name: 'inventory-transaction-new',
            builder: (context, state) => const InventoryTransactionFormScreen(),
          ),

          // ════════════════════════════════════════════
          // SALES
          // ════════════════════════════════════════════
          GoRoute(
            path: '/sales',
            name: 'sales',
            builder: (context, state) => const InvoicesListScreen(),
            routes: [
              GoRoute(
                path: 'new',
                name: 'invoice-new',
                builder: (context, state) => InvoiceFormScreen(
                  customerId: state.uri.queryParameters['customer'],
                  dealId: state.uri.queryParameters['deal'],
                ),
              ),
              GoRoute(
                path: 'customers',
                name: 'customers',
                builder: (context, state) => const CustomersScreen(),
                routes: [
                  GoRoute(
                    path: 'new',
                    name: 'customer-new',
                    builder: (context, state) => const CustomerFormScreen(),
                  ),
                  GoRoute(
                    path: ':id/edit',
                    name: 'customer-edit',
                    builder: (context, state) => CustomerFormScreen(
                      customerId: state.pathParameters['id'],
                    ),
                  ),
                  GoRoute(
                    path: ':id',
                    name: 'customer-details',
                    builder: (context, state) => CustomerProfileScreen(
                      customerId: state.pathParameters['id']!,
                    ),
                  ),
                ],
              ),
              GoRoute(
                path: ':id',
                name: 'invoice-details',
                builder: (context, state) => InvoiceDetailsScreen(
                  invoiceId: state.pathParameters['id']!,
                ),
              ),
            ],
          ),

          // ════════════════════════════════════════════
          // CRM: pipeline, tasks, leads
          // ════════════════════════════════════════════
          ...crmRoutes,

          // ════════════════════════════════════════════
          // PAYMENTS & EXPENSES
          // ════════════════════════════════════════════
          GoRoute(
            path: '/payments',
            name: 'payments',
            builder: (context, state) => const PaymentsScreen(),
          ),
          GoRoute(
            path: '/expenses',
            name: 'expenses',
            builder: (context, state) => const ExpensesScreen(),
            routes: [
              GoRoute(
                path: 'new',
                name: 'expense-new',
                builder: (context, state) => const ExpenseFormScreen(),
              ),
              GoRoute(
                path: ':id/edit',
                name: 'expense-edit',
                builder: (context, state) => ExpenseFormScreen(
                  expenseId: state.pathParameters['id'],
                ),
              ),
            ],
          ),

          // ════════════════════════════════════════════
          // ACCOUNTING
          // ════════════════════════════════════════════
          GoRoute(
            path: '/accounting',
            name: 'accounting',
            builder: (context, state) => const ChartOfAccountsScreen(),
            routes: [
              GoRoute(
                path: 'journal',
                name: 'journal',
                builder: (context, state) => const JournalEntriesListScreen(),
                routes: [
                  GoRoute(
                    path: 'new',
                    name: 'journal-new',
                    builder: (context, state) => const JournalEntryFormScreen(),
                  ),
                  GoRoute(
                    path: ':id',
                    name: 'journal-details',
                    builder: (context, state) => JournalEntryDetailsScreen(
                      entryId: state.pathParameters['id']!,
                    ),
                  ),
                ],
              ),
              GoRoute(
                path: 'reports/trial-balance',
                name: 'trial-balance',
                builder: (context, state) => const TrialBalanceScreen(),
              ),
              GoRoute(
                path: 'reports/income-statement',
                name: 'income-statement',
                builder: (context, state) => const IncomeStatementScreen(),
              ),
              GoRoute(
                path: 'reports/balance-sheet',
                name: 'balance-sheet',
                builder: (context, state) => const BalanceSheetScreen(),
              ),
            ],
          ),

          // ════════════════════════════════════════════
          // REPORTS HUB
          // ════════════════════════════════════════════
          GoRoute(
            path: '/reports',
            name: 'reports',
            builder: (context, state) => const ReportsHubScreen(),
            routes: [
              GoRoute(
                path: 'receivables/ar-aging',
                name: 'ar-aging',
                builder: (context, state) => const ArAgingScreen(),
              ),
              GoRoute(
                path: 'receivables/customer-statement',
                name: 'customer-statement',
                builder: (context, state) => const CustomerStatementScreen(),
              ),
              GoRoute(
                path: 'sales/by-product',
                name: 'sales-by-product',
                builder: (context, state) => const SalesByProductScreen(),
              ),
              GoRoute(
                path: 'sales/by-customer',
                name: 'sales-by-customer',
                builder: (context, state) => const SalesByCustomerScreen(),
              ),
              GoRoute(
                path: 'sales/invoice-register',
                name: 'invoice-register',
                builder: (context, state) => const InvoiceRegisterScreen(),
              ),
              GoRoute(
                path: 'inventory/low-stock',
                name: 'low-stock',
                builder: (context, state) => const LowStockScreen(),
              ),
              GoRoute(
                path: 'inventory/valuation',
                name: 'stock-valuation',
                builder: (context, state) => const StockValuationScreen(),
              ),
              GoRoute(
                path: 'inventory/movement',
                name: 'stock-movement',
                builder: (context, state) => const StockMovementReportScreen(),
              ),
            ],
          ),

          // ════════════════════════════════════════════
          // ✅ SOCIAL MEDIA & WHATSAPP & FACEBOOK
          // ════════════════════════════════════════════
          GoRoute(
            path: '/social-media',
            name: 'social-media',
            builder: (context, state) => const SocialMediaScreen(),
          ),
          GoRoute(
            path: '/whatsapp-inbox',
            name: 'whatsapp-inbox',
            builder: (context, state) => AppPage(
              route: '/whatsapp-inbox',
              title: 'social_whatsapp'.tr(),
              body: const WhatsAppInboxScreen(),
            ),
          ),
          GoRoute(
            path: '/facebook-inbox',
            name: 'facebook-inbox',
            builder: (context, state) => AppPage(
              route: '/facebook-inbox',
              title: 'social_facebook'.tr(),
              body: const FacebookInboxScreen(),
            ),
          ),
          GoRoute(
            path: '/whatsapp-admin',
            name: 'whatsapp-admin',
            builder: (context, state) => const AdminDashboardScreen(),
          ),

          // ════════════════════════════════════════════
          // ➕ ADMIN / SETTINGS
          // ════════════════════════════════════════════
          GoRoute(
            path: '/users',
            name: 'users',
            builder: (context, state) => const UsersScreen(),
            routes: [
              GoRoute(
                path: 'new',
                name: 'user-new',
                builder: (context, state) => const UserFormScreen(),
              ),
              GoRoute(
                path: ':id/edit',
                name: 'user-edit',
                builder: (context, state) => UserFormScreen(
                  userId: state.pathParameters['id'],
                ),
              ),
              GoRoute(
                path: ':id',
                name: 'user-details',
                redirect: (context, state) =>
                    '/users/${state.pathParameters['id']}/edit',
              ),
            ],
          ),
          GoRoute(
            path: '/roles',
            name: 'roles',
            builder: (context, state) => const RolesScreen(),
            routes: [
              GoRoute(
                path: ':id/permissions',
                name: 'role-permissions',
                redirect: (context, state) => '/roles',
              ),
            ],
          ),
          GoRoute(
            path: '/settings',
            name: 'settings',
            builder: (context, state) => const SettingsScreen(),
          ),
          GoRoute(
            path: '/audit-logs',
            name: 'audit-logs',
            builder: (context, state) => const AuditLogScreen(),
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'page_not_found'.tr(args: [state.uri.path]),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => context.go('/dashboard'),
              child: Text('nav_dashboard'.tr()),
            ),
          ],
        ),
      ),
    ),
  );
});
