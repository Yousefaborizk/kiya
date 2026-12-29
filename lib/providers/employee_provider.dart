import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/paging/paged_notifier.dart';

import '../data/models/employee_model.dart';
import 'service_providers.dart';

class EmployeeFilter {
  final String? departmentId;
  final String? jobTitleId;
  final String? status;
  final String search;

  const EmployeeFilter({
    this.departmentId,
    this.jobTitleId,
    this.status,
    this.search = '',
  });

  EmployeeFilter copyWith({
    String? departmentId,
    String? jobTitleId,
    String? status,
    String? search,
    bool clearDepartment = false,
    bool clearJobTitle = false,
    bool clearStatus = false,
  }) {
    return EmployeeFilter(
      departmentId:
          clearDepartment ? null : (departmentId ?? this.departmentId),
      jobTitleId: clearJobTitle ? null : (jobTitleId ?? this.jobTitleId),
      status: clearStatus ? null : (status ?? this.status),
      search: search ?? this.search,
    );
  }
}

final employeeFilterProvider =
    StateProvider<EmployeeFilter>((ref) => const EmployeeFilter());

class EmployeesNotifier extends PagedNotifier<EmployeeModel> {
  @override
  bool get debounce => ref.read(employeeFilterProvider).search.isNotEmpty;

  @override
  Future<List<EmployeeModel>> Function(int, int) setup() {
    final filter = ref.watch(employeeFilterProvider);
    final service = ref.watch(employeeServiceProvider);
    return (from, to) => service.getEmployees(
          departmentId: filter.departmentId,
          jobTitleId: filter.jobTitleId,
          status: filter.status,
          search: filter.search,
          from: from,
          to: to,
        );
  }
}

final employeesListProvider =
    AsyncNotifierProvider.autoDispose<EmployeesNotifier, List<EmployeeModel>>(
        EmployeesNotifier.new);

final employeeByIdProvider =
    FutureProvider.autoDispose.family<EmployeeModel?, String>((ref, id) async {
  final service = ref.watch(employeeServiceProvider);
  return service.getEmployeeById(id);
});
