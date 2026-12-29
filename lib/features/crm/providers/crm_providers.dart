import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/crm_service.dart';
import '../models/crm_models.dart';

final crmServiceProvider = Provider<CrmService>((ref) => CrmService());

final crmStagesProvider = FutureProvider.autoDispose<List<CrmStage>>(
    (ref) => ref.watch(crmServiceProvider).getStages());

final crmTeamProvider = FutureProvider.autoDispose<List<CrmMember>>(
    (ref) => ref.watch(crmServiceProvider).getTeam());

/// Viewers can look at the CRM but not change it. The database enforces this;
/// here it only hides the buttons.
final crmCanEditProvider =
    Provider.autoDispose<bool>((ref) => _me(ref)?.canEdit ?? false);

final crmCanManageProvider =
    Provider.autoDispose<bool>((ref) => _me(ref)?.canManage ?? false);

CrmMember? _me(Ref ref) {
  final id = ref.watch(crmServiceProvider).userId;
  final team = ref.watch(crmTeamProvider).valueOrNull ?? const [];
  return team.where((m) => m.id == id).firstOrNull;
}

/// Refreshes the provider that calls it whenever someone changes [table].
void _refreshOnChange(Ref ref, String table) {
  final service = ref.watch(crmServiceProvider);
  final channel = service.onChange(table, ref.invalidateSelf);
  ref.onDispose(() => service.close(channel));
}

final crmBoardProvider = FutureProvider.autoDispose<List<CrmDeal>>((ref) {
  _refreshOnChange(ref, 'crm_deals');
  return ref.watch(crmServiceProvider).getBoardDeals();
});

final crmDealProvider = FutureProvider.autoDispose.family<CrmDeal?, String>(
    (ref, id) => ref.watch(crmServiceProvider).getDeal(id));

final crmCustomerDealsProvider = FutureProvider.autoDispose
    .family<List<CrmDeal>, String>(
        (ref, id) => ref.watch(crmServiceProvider).getCustomerDeals(id));

/// True: only the tasks assigned to the signed-in user.
final crmMyTasksOnlyProvider = StateProvider<bool>((ref) => true);

final crmOpenTasksProvider = FutureProvider.autoDispose<List<CrmTask>>((ref) {
  _refreshOnChange(ref, 'crm_tasks');
  final service = ref.watch(crmServiceProvider);
  return service.getOpenTasks(
      assignedTo: ref.watch(crmMyTasksOnlyProvider) ? service.userId : null);
});

final crmDoneTasksProvider = FutureProvider.autoDispose<List<CrmTask>>((ref) {
  final service = ref.watch(crmServiceProvider);
  return service.getDoneTasks(
      assignedTo: ref.watch(crmMyTasksOnlyProvider) ? service.userId : null);
});

/// A customer or a deal: exactly one of the two is set.
typedef CrmScope = ({String? customerId, String? dealId});

final crmRelatedTasksProvider = FutureProvider.autoDispose
    .family<List<CrmTask>, CrmScope>((ref, scope) => ref
        .watch(crmServiceProvider)
        .getRelatedTasks(customerId: scope.customerId, dealId: scope.dealId));

final crmCustomerSummaryProvider = FutureProvider.autoDispose
    .family<CustomerSummary, String>(
        (ref, id) => ref.watch(crmServiceProvider).getCustomerSummary(id));

typedef LeadQuery = ({LeadSource source, String search});

final crmLeadsProvider = FutureProvider.autoDispose
    .family<List<CrmLead>, LeadQuery>((ref, q) =>
        ref.watch(crmServiceProvider).getLeads(q.source, search: q.search));

final crmLinkedCustomerProvider = FutureProvider.autoDispose
    .family<String?, ({LeadSource source, String id})>((ref, key) =>
        ref.watch(crmServiceProvider).getLinkedCustomer(key.source, key.id));

class TimelineState {
  final List<TimelineEntry> entries;
  final bool hasMore;
  const TimelineState(this.entries, this.hasMore);
}

class TimelineNotifier
    extends AutoDisposeFamilyAsyncNotifier<TimelineState, CrmScope> {
  static const _pageSize = 30;
  bool _loadingMore = false;

  Future<List<TimelineEntry>> _page(String? before) {
    final service = ref.read(crmServiceProvider);
    return arg.dealId != null
        ? service.getDealTimeline(arg.dealId!, before: before, limit: _pageSize)
        : service.getCustomerTimeline(arg.customerId!,
            before: before, limit: _pageSize);
  }

  @override
  Future<TimelineState> build(CrmScope arg) async {
    final first = await _page(null);
    return TimelineState(first, first.length == _pageSize);
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (current == null || !current.hasMore || _loadingMore) return;
    _loadingMore = true;
    try {
      final next = await _page(current.entries.last.rawAt);
      // A refresh may have replaced the list while this page was loading.
      if (!identical(state.valueOrNull, current)) return;
      state = AsyncData(TimelineState(
          [...current.entries, ...next], next.length == _pageSize));
    } finally {
      _loadingMore = false;
    }
  }
}

final crmTimelineProvider = AsyncNotifierProvider.autoDispose
    .family<TimelineNotifier, TimelineState, CrmScope>(TimelineNotifier.new);

/// Reloads everything a change to a deal, a task or a note can affect.
void refreshCrm(WidgetRef ref) {
  ref.invalidate(crmBoardProvider);
  ref.invalidate(crmDealProvider);
  ref.invalidate(crmCustomerDealsProvider);
  ref.invalidate(crmOpenTasksProvider);
  ref.invalidate(crmDoneTasksProvider);
  ref.invalidate(crmRelatedTasksProvider);
  ref.invalidate(crmCustomerSummaryProvider);
  ref.invalidate(crmTimelineProvider);
}
