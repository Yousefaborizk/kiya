import 'package:flutter/foundation.dart';

// =====================================================
// HunterJob — mirrors public.hunter_jobs
// =====================================================
@immutable
class HunterJob {
  final String id;
  final String userId;
  final String industry;
  final List<String> products;
  final List<String> targetCountries;
  final String? notes;
  final String status; // pending|searching|scoring|drafting|completed|failed
  final int progress; // 0..100
  final String? errorMessage;
  final List<String> queriesGenerated;
  final int rawResultsCount;
  final int leadsCount;
  final String? providerUsed;
  final List<String> customerTypes;
  final int knownSkipped; // companies an earlier search already found
  final String? stateCode; // why it waits, failed or is partial
  final DateTime? nextRunAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  const HunterJob({
    required this.id,
    required this.userId,
    required this.industry,
    required this.products,
    required this.targetCountries,
    this.notes,
    required this.status,
    required this.progress,
    this.errorMessage,
    required this.queriesGenerated,
    required this.rawResultsCount,
    required this.leadsCount,
    this.providerUsed,
    this.customerTypes = const [],
    this.knownSkipped = 0,
    this.stateCode,
    this.nextRunAt,
    this.startedAt,
    this.completedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  // ── Convenience getters ────────────────────────────
  bool get isActive =>
      status == 'pending' ||
      status == 'searching' ||
      status == 'scoring' ||
      status == 'drafting';

  bool get isCompleted => status == 'completed';
  bool get hasFailed => status == 'failed';
  bool get isTerminal => isCompleted || hasFailed;

  /// It paused by itself and will go on without help.
  bool get isWaiting => isActive && stateCode != null;

  /// Translation key of what is happening now.
  String get stageKey => status == 'searching' && progress >= 25
      ? 'hunter_stage_reading'
      : 'hunter_stage_$status';

  factory HunterJob.fromJson(Map<String, dynamic> json) {
    return HunterJob(
      id: json['id'] as String,
      userId: json['user_id'] as String? ?? '',
      industry: json['industry'] as String? ?? '',
      products: _asStringList(json['products']),
      targetCountries: _asStringList(json['target_countries']),
      notes: json['notes'] as String?,
      status: json['status'] as String? ?? 'pending',
      progress: (json['progress'] as num?)?.toInt() ?? 0,
      errorMessage: json['error_message'] as String?,
      queriesGenerated: _asStringList(json['queries_generated']),
      rawResultsCount: (json['raw_results_count'] as num?)?.toInt() ?? 0,
      leadsCount: (json['leads_count'] as num?)?.toInt() ?? 0,
      providerUsed: json['provider_used'] as String?,
      customerTypes: _asStringList(json['customer_types']),
      knownSkipped: (json['known_skipped'] as num?)?.toInt() ?? 0,
      stateCode: json['state_code'] as String?,
      nextRunAt: _asDateTime(json['next_run_at']),
      startedAt: _asDateTime(json['started_at']),
      completedAt: _asDateTime(json['completed_at']),
      createdAt: _asDateTime(json['created_at']) ?? DateTime.now().toUtc(),
      updatedAt: _asDateTime(json['updated_at']) ?? DateTime.now().toUtc(),
    );
  }
}

// =====================================================
// HunterLead — mirrors public.hunter_leads
// =====================================================
@immutable
class HunterLead {
  final String id;
  final String jobId;
  final String userId;
  final String companyName;
  final String? website;
  final String? country;
  final String? industry;
  final String? description;
  final String? contactUrl;
  final String? email;
  final String? phone;
  final String? whatsapp;
  final String? companyType;
  final DateTime? scoredAt; // null: not analysed yet
  final String sourceUrl;
  final String? sourceTitle;
  final String? sourceSnippet;
  final int score;
  final Map<String, int> scoreBreakdown;
  final List<String> scoreReasons;
  final String? outreachMessage;
  final String status; // new|saved|ignored|contacted
  final String? customerId; // set once the lead became a customer
  final DateTime createdAt;
  final DateTime updatedAt;

  const HunterLead({
    required this.id,
    required this.jobId,
    required this.userId,
    required this.companyName,
    this.website,
    this.country,
    this.industry,
    this.description,
    this.contactUrl,
    this.email,
    this.phone,
    this.whatsapp,
    this.companyType,
    this.scoredAt,
    required this.sourceUrl,
    this.sourceTitle,
    this.sourceSnippet,
    required this.score,
    required this.scoreBreakdown,
    required this.scoreReasons,
    this.outreachMessage,
    required this.status,
    this.customerId,
    required this.createdAt,
    required this.updatedAt,
  });

  // ── Convenience ────────────────────────────────────
  bool get hasMessage =>
      outreachMessage != null && outreachMessage!.trim().isNotEmpty;

  bool get isScored => scoredAt != null;

  bool get isHighScore => score >= 60;

  bool get isIgnored => status == 'ignored';

  bool get hasContact => email != null || phone != null || whatsapp != null;

  /// The number to open in WhatsApp: the one on the company's site, or its
  /// phone when that is a mobile (landlines have no WhatsApp chat).
  String? get whatsappNumber =>
      whatsapp ?? (phone != null && _mobile.hasMatch(phone!) ? phone : null);

  static final _mobile = RegExp(
      r'^\+(201[0125]|9665|9715|9656|9655|9659|9743|9745|9746|9747|861)');

  String get scoreTier {
    if (score >= 80) return 'hot';
    if (score >= 60) return 'warm';
    if (score >= 40) return 'cold';
    return 'low';
  }

  factory HunterLead.fromJson(Map<String, dynamic> json) {
    return HunterLead(
      id: json['id'] as String,
      jobId: json['job_id'] as String? ?? '',
      userId: json['user_id'] as String? ?? '',
      companyName: json['company_name'] as String? ?? 'Unknown',
      website: _asNullableString(json['website']),
      country: _asNullableString(json['country']),
      industry: _asNullableString(json['industry']),
      description: _asNullableString(json['description']),
      contactUrl: _asNullableString(json['contact_url']),
      email: _asNullableString(json['email']),
      phone: _asNullableString(json['phone']),
      whatsapp: _asNullableString(json['whatsapp']),
      companyType: _asNullableString(json['company_type']),
      scoredAt: _asDateTime(json['scored_at']),
      sourceUrl: json['source_url'] as String? ?? '',
      sourceTitle: _asNullableString(json['source_title']),
      sourceSnippet: _asNullableString(json['source_snippet']),
      score: (json['score'] as num?)?.toInt() ?? 0,
      scoreBreakdown: _asIntMap(json['score_breakdown']),
      scoreReasons: _asStringList(json['score_reasons']),
      outreachMessage: _asNullableString(json['outreach_message']),
      status: json['status'] as String? ?? 'new',
      customerId: json['customer_id'] as String?,
      createdAt: _asDateTime(json['created_at']) ?? DateTime.now().toUtc(),
      updatedAt: _asDateTime(json['updated_at']) ?? DateTime.now().toUtc(),
    );
  }
}

/// What the list of companies shows.
enum LeadFilter {
  all,
  strong,
  contact,
  saved,
  hidden;

  bool accepts(HunterLead lead) => switch (this) {
        hidden => lead.isIgnored,
        _ when lead.isIgnored => false,
        all => true,
        strong => lead.isHighScore,
        contact => lead.hasContact,
        saved => lead.status == 'saved' || lead.status == 'contacted',
      };
}

/// Splits what people type between commas: English, Arabic or Chinese ones.
List<String> splitList(String text) => text
    .split(RegExp(r'[,،，、;؛\n]'))
    .map((e) => e.trim())
    .where((e) => e.isNotEmpty)
    .toList();

// =====================================================
// Helpers
// =====================================================

List<String> _asStringList(dynamic value) {
  if (value == null) return const [];
  if (value is List) {
    return value
        .whereType<Object?>()
        .map((e) => e?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
  }
  return const [];
}

String? _asNullableString(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

DateTime? _asDateTime(dynamic v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  return DateTime.tryParse(v.toString());
}

Map<String, int> _asIntMap(dynamic v) {
  if (v is! Map) return const {};
  final out = <String, int>{};
  v.forEach((k, val) {
    final n = val is num ? val.toInt() : int.tryParse(val?.toString() ?? '');
    if (n != null) out[k.toString()] = n;
  });
  return Map.unmodifiable(out);
}

// =====================================================
// Exception type
// =====================================================
class HunterException implements Exception {
  final String message;
  final String? code;
  final int? statusCode;
  final bool isRetryable;

  const HunterException(
    this.message, {
    this.code,
    this.statusCode,
    this.isRetryable = false,
  });

  @override
  String toString() => message;
}
