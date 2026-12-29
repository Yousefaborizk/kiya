import 'package:flutter/foundation.dart';

double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

DateTime? _time(dynamic v) =>
    v == null ? null : DateTime.tryParse(v.toString())?.toLocal();

@immutable
class CrmStage {
  final String id;
  final String code;
  final String name;
  final String? nameEn;
  final String? nameZh;
  final int probability;
  final String kind; // open | won | lost

  const CrmStage({
    required this.id,
    required this.code,
    required this.name,
    this.nameEn,
    this.nameZh,
    required this.probability,
    required this.kind,
  });

  bool get isOpen => kind == 'open';
  bool get isWon => kind == 'won';
  bool get isLost => kind == 'lost';

  String label(String languageCode) => switch (languageCode) {
        'en' => nameEn ?? name,
        'zh' => nameZh ?? name,
        _ => name,
      };

  factory CrmStage.fromJson(Map<String, dynamic> json) => CrmStage(
        id: json['id'] as String,
        code: json['code'] as String,
        name: json['name'] as String,
        nameEn: json['name_en'] as String?,
        nameZh: json['name_zh'] as String?,
        probability: (json['probability'] as num).toInt(),
        kind: json['kind'] as String,
      );
}

@immutable
class CrmDeal {
  final String id;
  final String title;
  final String? customerId;
  final String? customerName;
  final String stageId;
  final double value;
  final String currency;
  final DateTime? expectedCloseDate;
  final String? ownerId;
  final String source;
  final String? notes;
  final String? lostReason;
  final String? invoiceId;
  final DateTime stageChangedAt;
  final DateTime? closedAt;

  const CrmDeal({
    required this.id,
    required this.title,
    this.customerId,
    this.customerName,
    required this.stageId,
    required this.value,
    required this.currency,
    this.expectedCloseDate,
    this.ownerId,
    required this.source,
    this.notes,
    this.lostReason,
    this.invoiceId,
    required this.stageChangedAt,
    this.closedAt,
  });

  bool get isOpen => closedAt == null;

  /// The expected closing day has passed and the deal is still open.
  bool isLate(DateTime now) =>
      isOpen &&
      expectedCloseDate != null &&
      expectedCloseDate!.isBefore(DateTime(now.year, now.month, now.day));

  CrmDeal movedTo(CrmStage stage, {String? lostReason}) => CrmDeal(
        id: id,
        title: title,
        customerId: customerId,
        customerName: customerName,
        stageId: stage.id,
        value: value,
        currency: currency,
        expectedCloseDate: expectedCloseDate,
        ownerId: ownerId,
        source: source,
        notes: notes,
        lostReason: stage.isLost ? lostReason : null,
        invoiceId: invoiceId,
        stageChangedAt: DateTime.now(),
        closedAt: stage.isOpen ? null : DateTime.now(),
      );

  factory CrmDeal.fromJson(Map<String, dynamic> json) => CrmDeal(
        id: json['id'] as String,
        title: json['title'] as String,
        customerId: json['customer_id'] as String?,
        customerName: (json['customers'] as Map?)?['name'] as String?,
        stageId: json['stage_id'] as String,
        value: _num(json['value']),
        currency: json['currency'] as String? ?? 'EGP',
        // A plain date: no time zone shift.
        expectedCloseDate: json['expected_close_date'] == null
            ? null
            : DateTime.parse(json['expected_close_date'] as String),
        ownerId: json['owner_id'] as String?,
        source: json['source'] as String? ?? 'manual',
        notes: json['notes'] as String?,
        lostReason: json['lost_reason'] as String?,
        invoiceId: json['invoice_id'] as String?,
        stageChangedAt: _time(json['stage_changed_at']) ?? DateTime.now(),
        closedAt: _time(json['closed_at']),
      );
}

enum TaskBucket { overdue, today, week, later }

@immutable
class CrmTask {
  static const types = [
    'follow_up', 'call', 'meeting', 'message', 'email', 'quote', 'other', //
  ];
  static const priorities = ['low', 'normal', 'high'];

  final String id;
  final String title;
  final String? notes;
  final String type;
  final String priority;
  final String status; // open | done | cancelled
  final DateTime dueAt;
  final int? remindMinutes;
  final String? assignedTo;
  final String? customerId;
  final String? customerName;
  final String? dealId;
  final String? dealTitle;
  final String? createdBy;
  final DateTime? completedAt;

  const CrmTask({
    required this.id,
    required this.title,
    this.notes,
    required this.type,
    required this.priority,
    required this.status,
    required this.dueAt,
    this.remindMinutes,
    this.assignedTo,
    this.customerId,
    this.customerName,
    this.dealId,
    this.dealTitle,
    this.createdBy,
    this.completedAt,
  });

  bool get isOpen => status == 'open';

  TaskBucket bucket(DateTime now) {
    if (dueAt.isBefore(now)) return TaskBucket.overdue;
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    if (dueAt.isBefore(tomorrow)) return TaskBucket.today;
    final weekEnd = DateTime(now.year, now.month, now.day + 8);
    return dueAt.isBefore(weekEnd) ? TaskBucket.week : TaskBucket.later;
  }

  factory CrmTask.fromJson(Map<String, dynamic> json) => CrmTask(
        id: json['id'] as String,
        title: json['title'] as String,
        notes: json['notes'] as String?,
        type: json['type'] as String? ?? 'other',
        priority: json['priority'] as String? ?? 'normal',
        status: json['status'] as String? ?? 'open',
        dueAt: _time(json['due_at'])!,
        remindMinutes: (json['remind_minutes'] as num?)?.toInt(),
        assignedTo: json['assigned_to'] as String?,
        customerId: json['customer_id'] as String?,
        customerName: (json['customers'] as Map?)?['name'] as String?,
        dealId: json['deal_id'] as String?,
        dealTitle: (json['crm_deals'] as Map?)?['title'] as String?,
        createdBy: json['created_by'] as String?,
        completedAt: _time(json['completed_at']),
      );
}

@immutable
class CrmMember {
  final String id;
  final String name;
  final bool canEdit;
  final bool canManage; // may delete deals and other people's tasks

  const CrmMember(
      {required this.id,
      required this.name,
      required this.canEdit,
      this.canManage = false});

  factory CrmMember.fromJson(Map<String, dynamic> json) => CrmMember(
        id: json['id'] as String,
        name: json['full_name'] as String? ?? '-',
        canEdit: json['can_edit'] as bool? ?? false,
        canManage: json['can_manage'] as bool? ?? false,
      );
}

@immutable
class TimelineEntry {
  /// Kinds a person writes; everything else is recorded by the system.
  static const manualKinds = ['note', 'call', 'meeting', 'email'];

  /// The time exactly as the server sent it: the web build keeps milliseconds
  /// only, and a rounded value would skip rows when loading the next page.
  final String rawAt;
  final DateTime at;
  final String kind;
  final String? body;
  final String? refType;
  final String? refId;
  final String? actor;
  final Map<String, dynamic> meta;

  const TimelineEntry({
    required this.rawAt,
    required this.at,
    required this.kind,
    this.body,
    this.refType,
    this.refId,
    this.actor,
    this.meta = const {},
  });

  bool get isManual => manualKinds.contains(kind);
  String? get eventId => meta['event_id'] as String?;

  factory TimelineEntry.fromJson(Map<String, dynamic> json) => TimelineEntry(
        rawAt: json['at'] as String,
        at: _time(json['at'])!,
        kind: json['kind'] as String,
        body: json['body'] as String?,
        refType: json['ref_type'] as String?,
        refId: json['ref_id'] as String?,
        actor: json['actor'] as String?,
        meta: Map<String, dynamic>.from(json['meta'] as Map? ?? const {}),
      );

  /// A row of `crm_events`, used for the history of a single deal.
  factory TimelineEntry.fromEvent(Map<String, dynamic> json) => TimelineEntry(
        rawAt: json['created_at'] as String,
        at: _time(json['created_at'])!,
        kind: json['kind'] as String,
        body: json['body'] as String?,
        actor: json['created_by'] as String?,
        meta: {
          ...Map<String, dynamic>.from(json['metadata'] as Map? ?? const {}),
          'event_id': json['id'],
        },
      );
}

@immutable
class CustomerSummary {
  final double invoiced;
  final double paid;
  final int openDeals;
  final int openTasks;

  const CustomerSummary({
    required this.invoiced,
    required this.paid,
    required this.openDeals,
    required this.openTasks,
  });

  double get balance => invoiced - paid;

  factory CustomerSummary.fromJson(Map<String, dynamic> json) =>
      CustomerSummary(
        invoiced: _num(json['invoiced']),
        paid: _num(json['paid']),
        openDeals: (json['open_deals'] as num? ?? 0).toInt(),
        openTasks: (json['open_tasks'] as num? ?? 0).toInt(),
      );
}

enum LeadSource { hunter, whatsapp, facebook }

/// Someone who is not a customer yet: a found company or a conversation.
@immutable
class CrmLead {
  final LeadSource source;
  final String id;
  final String name;
  final String? phone;
  final String? email;
  final String? website;
  final String? country;
  final String? details;
  final int? score;
  final DateTime? lastActivity;
  final String? customerId;

  const CrmLead({
    required this.source,
    required this.id,
    required this.name,
    this.phone,
    this.email,
    this.website,
    this.country,
    this.details,
    this.score,
    this.lastActivity,
    this.customerId,
  });

  factory CrmLead.fromHunter(Map<String, dynamic> json) => CrmLead(
        source: LeadSource.hunter,
        id: json['id'] as String,
        name: json['company_name'] as String? ?? '',
        phone: json['whatsapp'] as String? ?? json['phone'] as String?,
        email: json['email'] as String?,
        website: json['website'] as String?,
        country: json['country'] as String?,
        details: json['description'] as String?,
        score: (json['score'] as num?)?.toInt(),
        lastActivity: _time(json['created_at']),
        customerId: json['customer_id'] as String?,
      );

  factory CrmLead.fromWhatsApp(Map<String, dynamic> json) {
    final phone = whatsAppNumber(json['customer_phone'] as String? ?? '');
    return CrmLead(
      source: LeadSource.whatsapp,
      id: json['id'] as String,
      name: _nameOr(json['customer_name'], phone),
      phone: phone,
      details: json['last_message_preview'] as String?,
      lastActivity: _time(json['last_message_at']),
      customerId: json['customer_id'] as String?,
    );
  }

  factory CrmLead.fromFacebook(Map<String, dynamic> json) => CrmLead(
        source: LeadSource.facebook,
        id: json['id'] as String,
        name: _nameOr(json['customer_name'], 'Messenger'),
        details: json['last_message_preview'] as String?,
        lastActivity: _time(json['last_message_at']),
        customerId: json['customer_id'] as String?,
      );
}

String _nameOr(dynamic name, String fallback) {
  final text = (name as String? ?? '').trim();
  return text.isEmpty || text.contains('@') ? fallback : text;
}

/// "201012345678@s.whatsapp.net" → "+201012345678"
String whatsAppNumber(String raw) {
  final digits = raw.split('@').first.replaceAll(RegExp(r'\D'), '');
  return digits.isEmpty ? '' : '+$digits';
}

@immutable
class CustomerMatch {
  final String id;
  final String name;
  final String? code;
  final String? phone;
  final String matchedOn; // phone | email | website | name

  const CustomerMatch({
    required this.id,
    required this.name,
    this.code,
    this.phone,
    required this.matchedOn,
  });

  factory CustomerMatch.fromJson(Map<String, dynamic> json) => CustomerMatch(
        id: json['id'] as String,
        name: json['name'] as String,
        code: json['customer_code'] as String?,
        phone: json['phone'] as String?,
        matchedOn: json['matched_on'] as String,
      );
}

/// Sums per currency: amounts in different currencies are never added up.
Map<String, double> totalsByCurrency(
  Iterable<CrmDeal> deals, {
  double Function(CrmDeal deal)? weight,
}) {
  final totals = <String, double>{};
  for (final deal in deals) {
    final amount = deal.value * (weight?.call(deal) ?? 1);
    if (amount == 0) continue;
    totals.update(deal.currency, (v) => v + amount, ifAbsent: () => amount);
  }
  return totals;
}
