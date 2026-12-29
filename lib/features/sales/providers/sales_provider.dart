import 'package:flutter_riverpod/flutter_riverpod.dart';



import '../../../core/paging/paged_notifier.dart';

import '../data/services/sales_service.dart';
import '../models/customer_model.dart';
import '../models/invoice_model.dart';
import '../models/payment_model.dart';

// ============================================
// SERVICE PROVIDER
// ============================================
final salesServiceProvider = Provider<SalesService>((ref) {
  return SalesService();
});

// ============================================
// CUSTOMERS
// ============================================
class CustomerFilter {
  final String search;

  const CustomerFilter({this.search = ''});

  CustomerFilter copyWith({String? search}) {
    return CustomerFilter(search: search ?? this.search);
  }
}

final customerFilterProvider =
    StateProvider<CustomerFilter>((ref) => const CustomerFilter());

/// قائمة كل العملاء (مع فلترة البحث)
class CustomersNotifier extends PagedNotifier<CustomerModel> {
  @override
  bool get debounce => ref.read(customerFilterProvider).search.isNotEmpty;

  @override
  Future<List<CustomerModel>> Function(int, int) setup() {
    final filter = ref.watch(customerFilterProvider);
    final service = ref.watch(salesServiceProvider);
    return (from, to) => service.getCustomers(search: filter.search, from: from, to: to);
  }
}

final customersListProvider =
    AsyncNotifierProvider.autoDispose<CustomersNotifier, List<CustomerModel>>(
        CustomersNotifier.new);

/// كل العملاء بدون فلتر البحث بتاع شاشة العملاء (للفواتير والتقارير)
final allCustomersProvider =
    FutureProvider.autoDispose<List<CustomerModel>>((ref) async {
  return ref.watch(salesServiceProvider).getCustomers();
});

/// عميل واحد بالـ id (للـ profile / edit)
final customerByIdProvider =
    FutureProvider.autoDispose.family<CustomerModel?, String>((ref, id) async {
  final service = ref.watch(salesServiceProvider);
  return service.getCustomerById(id);
});

// ============================================
// INVOICES
// ============================================
class InvoiceFilter {
  final String? status;
  final String search;
  const InvoiceFilter({this.status, this.search = ''});
}

final invoiceFilterProvider =
    StateProvider<InvoiceFilter>((ref) => const InvoiceFilter());

class InvoicesNotifier extends PagedNotifier<InvoiceModel> {
  @override
  bool get debounce => ref.read(invoiceFilterProvider).search.isNotEmpty;

  @override
  Future<List<InvoiceModel>> Function(int, int) setup() {
    final filter = ref.watch(invoiceFilterProvider);
    final service = ref.watch(salesServiceProvider);
    return (from, to) => service.getInvoices(
          status: filter.status,
          search: filter.search,
          from: from,
          to: to,
        );
  }
}

final invoicesListProvider =
    AsyncNotifierProvider.autoDispose<InvoicesNotifier, List<InvoiceModel>>(
        InvoicesNotifier.new);

final invoiceByIdProvider =
    FutureProvider.autoDispose.family<InvoiceModel?, String>((ref, id) async {
  final service = ref.watch(salesServiceProvider);
  return service.getInvoiceById(id);
});

// ============================================
// PAYMENTS
// ============================================
final paymentsListProvider = FutureProvider.autoDispose
    .family<List<PaymentModel>, String>((ref, invoiceId) async {
  final service = ref.watch(salesServiceProvider);
  return service.getPayments(invoiceId);
});
