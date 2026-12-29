import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/postgrest_utils.dart';
import '../models/crm_models.dart';

class CrmService {
  final SupabaseClient _client;

  CrmService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  static const _dealColumns = '*, customers(name)';
  static const _taskColumns = '*, customers(name), crm_deals(title)';

  /// Closed deals stay on the board this long; older ones remain in the
  /// customer's own page.
  static const closedDealDays = 90;
  static const leadLimit = 200;

  String? get userId => _client.auth.currentUser?.id;

  List<T> _map<T>(dynamic rows, T Function(Map<String, dynamic>) convert) =>
      (rows as List).cast<Map<String, dynamic>>().map(convert).toList();

  // ── Lookups ───────────────────────────────────────────
  Future<List<CrmStage>> getStages() async => _map(
        await _client
            .from('crm_stages')
            .select()
            .eq('is_active', true)
            .order('position', ascending: true),
        CrmStage.fromJson,
      );

  Future<List<CrmMember>> getTeam() async =>
      _map(await _client.rpc('crm_team'), CrmMember.fromJson);

  // ── Deals ─────────────────────────────────────────────
  Future<List<CrmDeal>> getBoardDeals() async {
    final since = DateTime.now()
        .toUtc()
        .subtract(const Duration(days: closedDealDays))
        .toIso8601String();
    final rows = await fetchAllRows((from, to) => _client
        .from('crm_deals')
        .select(_dealColumns)
        .or('closed_at.is.null,closed_at.gte."$since"')
        .order('expected_close_date', ascending: true, nullsFirst: false)
        .order('created_at', ascending: false)
        .order('id')
        .range(from, to));
    return rows.map(CrmDeal.fromJson).toList();
  }

  Future<List<CrmDeal>> getCustomerDeals(String customerId) async => _map(
        await _client
            .from('crm_deals')
            .select(_dealColumns)
            .eq('customer_id', customerId)
            .order('created_at', ascending: false),
        CrmDeal.fromJson,
      );

  Future<CrmDeal?> getDeal(String id) async {
    final row = await _client
        .from('crm_deals')
        .select(_dealColumns)
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : CrmDeal.fromJson(row);
  }

  /// Creates the deal when [id] is null.
  Future<void> saveDeal(String? id, Map<String, dynamic> values) async {
    if (id == null) {
      await _client.from('crm_deals').insert(values).select('id').single();
    } else {
      await _updateOne('crm_deals', id, values);
    }
  }

  Future<void> moveDeal(String id, String stageId, {String? lostReason}) =>
      _updateOne('crm_deals', id, {
        'stage_id': stageId,
        'lost_reason': lostReason,
      });

  Future<void> linkInvoice(String dealId, String invoiceId) =>
      _updateOne('crm_deals', dealId, {'invoice_id': invoiceId});

  Future<void> deleteDeal(String id) => _deleteOne('crm_deals', id);

  // ── Tasks ─────────────────────────────────────────────
  Future<List<CrmTask>> getOpenTasks({String? assignedTo}) async {
    var query =
        _client.from('crm_tasks').select(_taskColumns).eq('status', 'open');
    if (assignedTo != null) query = query.eq('assigned_to', assignedTo);
    final rows = await fetchAllRows((from, to) =>
        query.order('due_at', ascending: true).order('id').range(from, to));
    return rows.map(CrmTask.fromJson).toList();
  }

  Future<List<CrmTask>> getDoneTasks({String? assignedTo}) async {
    var query =
        _client.from('crm_tasks').select(_taskColumns).eq('status', 'done');
    if (assignedTo != null) query = query.eq('assigned_to', assignedTo);
    return _map(
      await query.order('completed_at', ascending: false).limit(100),
      CrmTask.fromJson,
    );
  }

  /// Open tasks of one customer or one deal.
  Future<List<CrmTask>> getRelatedTasks(
      {String? customerId, String? dealId}) async {
    final query =
        _client.from('crm_tasks').select(_taskColumns).eq('status', 'open');
    return _map(
      await (dealId != null
              ? query.eq('deal_id', dealId)
              : query.eq('customer_id', customerId!))
          .order('due_at', ascending: true),
      CrmTask.fromJson,
    );
  }

  Future<void> saveTask(String? id, Map<String, dynamic> values) async {
    if (id == null) {
      await _client.from('crm_tasks').insert(values).select('id').single();
    } else {
      await _updateOne('crm_tasks', id, values);
    }
  }

  Future<void> setTaskStatus(String id, String status) =>
      _updateOne('crm_tasks', id, {'status': status});

  Future<void> postponeTask(CrmTask task, DateTime dueAt) => _updateOne(
      'crm_tasks', task.id, {'due_at': dueAt.toUtc().toIso8601String()});

  Future<void> deleteTask(String id) => _deleteOne('crm_tasks', id);

  // ── History ───────────────────────────────────────────
  Future<List<TimelineEntry>> getCustomerTimeline(
    String customerId, {
    String? before,
    int limit = 30,
  }) async =>
      _map(
        await _client.rpc('crm_customer_timeline', params: {
          'p_customer_id': customerId,
          'p_before': before,
          'p_limit': limit,
        }),
        TimelineEntry.fromJson,
      );

  Future<List<TimelineEntry>> getDealTimeline(
    String dealId, {
    String? before,
    int limit = 30,
  }) async {
    var query = _client.from('crm_events').select().eq('deal_id', dealId);
    if (before != null) query = query.lt('created_at', before);
    return _map(
      await query.order('created_at', ascending: false).limit(limit),
      TimelineEntry.fromEvent,
    );
  }

  Future<CustomerSummary> getCustomerSummary(String customerId) async =>
      CustomerSummary.fromJson(Map<String, dynamic>.from(await _client.rpc(
          'crm_customer_summary',
          params: {'p_customer_id': customerId}) as Map));

  Future<void> addEvent({
    String? customerId,
    String? dealId,
    required String kind,
    required String body,
  }) =>
      _client.from('crm_events').insert({
        'customer_id': customerId,
        'deal_id': dealId,
        'kind': kind,
        'body': body,
        'created_by': userId,
      });

  Future<void> deleteEvent(String id) => _deleteOne('crm_events', id);

  // ── Leads and conversations ───────────────────────────
  Future<List<CrmLead>> getLeads(LeadSource source,
      {String search = ''}) async {
    final (table, columns, searchIn, order, convert) = switch (source) {
      LeadSource.hunter => (
          'hunter_leads',
          'id,company_name,website,country,description,score,created_at,customer_id,email,phone,whatsapp',
          ['company_name', 'website', 'country'],
          'score',
          CrmLead.fromHunter,
        ),
      LeadSource.whatsapp => (
          'whatsapp_conversations',
          'id,customer_phone,customer_name,last_message_preview,last_message_at,customer_id',
          ['customer_name', 'customer_phone'],
          'last_message_at',
          CrmLead.fromWhatsApp,
        ),
      LeadSource.facebook => (
          'facebook_conversations',
          'id,customer_name,last_message_preview,last_message_at,customer_id',
          ['customer_name'],
          'last_message_at',
          CrmLead.fromFacebook,
        ),
    };
    var query =
        _client.from(table).select(columns).isFilter('customer_id', null);
    if (source == LeadSource.hunter) query = query.neq('status', 'ignored');
    if (search.trim().isNotEmpty) {
      query = query.or(containsAnyFilter(searchIn, search));
    }
    return _map(
      await query.order(order, ascending: false).order('id').limit(leadLimit),
      convert,
    );
  }

  /// The customer a lead or conversation is already linked to, if any.
  Future<String?> getLinkedCustomer(LeadSource source, String id) async {
    final table = switch (source) {
      LeadSource.hunter => 'hunter_leads',
      LeadSource.whatsapp => 'whatsapp_conversations',
      LeadSource.facebook => 'facebook_conversations',
    };
    final row = await _client
        .from(table)
        .select('customer_id')
        .eq('id', id)
        .maybeSingle();
    return row?['customer_id'] as String?;
  }

  Future<List<CustomerMatch>> findCustomers({
    String? name,
    String? phone,
    String? email,
    String? website,
  }) async =>
      _map(
        await _client.rpc('crm_find_customers', params: {
          'p_name': name,
          'p_phone': phone,
          'p_email': email,
          'p_website': website,
        }),
        CustomerMatch.fromJson,
      );

  /// Creates a customer, or links to [customerId]. Returns the customer's id.
  Future<String> convert(
    LeadSource source,
    String id, {
    Map<String, dynamic> customer = const {},
    String? customerId,
    Map<String, dynamic>? deal,
  }) async {
    final result = await _client.rpc('crm_convert', params: {
      'p_source': source.name,
      'p_source_id': id,
      'p_customer': customer,
      'p_customer_id': customerId,
      'p_deal': deal,
    });
    return (result as Map)['customer_id'] as String;
  }

  // ── Live updates ──────────────────────────────────────
  RealtimeChannel onChange(String table, void Function() callback) => _client
      .channel('crm:$table:${DateTime.now().microsecondsSinceEpoch}')
      .onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (_) => callback(),
      )
      .subscribe();

  Future<void> close(RealtimeChannel channel) => _client.removeChannel(channel);

  // Without permission the database changes no rows and reports no error, so
  // asking for the row back is what turns that into a visible failure.
  Future<void> _updateOne(
          String table, String id, Map<String, dynamic> values) =>
      _client.from(table).update(values).eq('id', id).select('id').single();

  Future<void> _deleteOne(String table, String id) =>
      _client.from(table).delete().eq('id', id).select('id').single();
}
