import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/paging/paged_notifier.dart';
import '../../accounting/data/models/account_model.dart';
import '../../accounting/providers/accounting_provider.dart';
import '../data/finance_service.dart';

final financeServiceProvider =
    Provider<FinanceService>((ref) => FinanceService());

final paymentFilterProvider =
    StateProvider.autoDispose<MoneyFilter>((ref) => const MoneyFilter());

class PaymentsNotifier extends PagedNotifier<PaymentRecord> {
  @override
  Future<List<PaymentRecord>> Function(int, int) setup() {
    final filter = ref.watch(paymentFilterProvider);
    final service = ref.watch(financeServiceProvider);
    return (from, to) => service.getPayments(filter, from, to);
  }
}

final allPaymentsProvider =
    AsyncNotifierProvider.autoDispose<PaymentsNotifier, List<PaymentRecord>>(
        PaymentsNotifier.new);

final expenseFilterProvider =
    StateProvider.autoDispose<MoneyFilter>((ref) => const MoneyFilter());

class ExpensesNotifier extends PagedNotifier<ExpenseModel> {
  @override
  Future<List<ExpenseModel>> Function(int, int) setup() {
    final filter = ref.watch(expenseFilterProvider);
    final service = ref.watch(financeServiceProvider);
    return (from, to) => service.getExpenses(filter, from, to);
  }
}

final expensesProvider =
    AsyncNotifierProvider.autoDispose<ExpensesNotifier, List<ExpenseModel>>(
        ExpensesNotifier.new);

final expenseByIdProvider = FutureProvider.autoDispose
    .family<ExpenseModel?, String>(
        (ref, id) => ref.watch(financeServiceProvider).getExpense(id));

/// Active accounts an expense can be booked on.
final expenseAccountsProvider =
    FutureProvider.autoDispose<List<AccountModel>>((ref) async {
  final accounts = await ref.watch(accountsListProvider.future);
  return accounts
      .where((a) => a.accountType == 'expense' && a.isActive)
      .toList();
});
