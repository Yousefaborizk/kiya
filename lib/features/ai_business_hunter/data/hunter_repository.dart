import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/hunter_models.dart';

class HunterRepository {
  final SupabaseClient _supabase;

  HunterRepository({SupabaseClient? client})
      : _supabase = client ?? Supabase.instance.client;

  Future<String> startHunt({
    required String industry,
    required List<String> products,
    required List<String> countries,
    String? notes,
    List<String> customerTypes = const [],
    String language = 'en',
  }) async {
    final cleanIndustry = industry.trim();
    final cleanProducts = _cleanList(products);
    final cleanCountries = _cleanList(countries);
    final cleanNotes = notes?.trim();

    if (cleanIndustry.length < 3) {
      throw const HunterException(
        'Industry must be at least 3 characters',
        code: 'VALIDATION',
      );
    }
    if (cleanProducts.isEmpty) {
      throw const HunterException(
        'Add at least one product',
        code: 'VALIDATION',
      );
    }
    if (cleanCountries.isEmpty) {
      throw const HunterException(
        'Add at least one target country',
        code: 'VALIDATION',
      );
    }

    // The server does the rest by itself, even if the app is closed.
    final data = await _invoke('hunter-search', {
      'industry': cleanIndustry,
      'products': cleanProducts,
      'target_countries': cleanCountries,
      if (cleanNotes != null && cleanNotes.isNotEmpty) 'notes': cleanNotes,
      'customer_types': customerTypes,
      'language': language,
    });
    return data['job_id'] as String;
  }

  /// The latest searches, newest first, updated live.
  Stream<List<HunterJob>> watchJobs() => _supabase
      .from('hunter_jobs')
      .stream(primaryKey: ['id'])
      .order('created_at', ascending: false)
      .limit(50)
      .map((rows) => rows.map(HunterJob.fromJson).toList(growable: false));

  Stream<List<HunterLead>> watchLeads(String jobId) => _supabase
      .from('hunter_leads')
      .stream(primaryKey: ['id'])
      .eq('job_id', jobId)
      .order('score', ascending: false)
      .map((rows) => rows.map(HunterLead.fromJson).toList(growable: false));

  /// Continues a search that failed, or analyses the companies it left out.
  Future<void> retryJob(String jobId) =>
      _invoke('hunter-extract', {'job_id': jobId});

  /// Writes a new message. Without [language], the company's own is used.
  Future<void> writeMessage(String leadId, {String? language}) =>
      _invoke('hunter-draft', {
        'lead_id': leadId,
        if (language != null) 'language': language,
      });

  /// This month's searches for the whole company: jobs, searches, tokens.
  Future<Map<String, dynamic>> usage() async =>
      (await _supabase.rpc('hunter_usage') as Map?)?.cast<String, dynamic>() ??
      const {};

  Future<void> updateLeadStatus(String leadId, String status) async {
    assert(
      const ['new', 'saved', 'ignored', 'contacted'].contains(status),
      'Invalid lead status: $status',
    );
    await _supabase
        .from('hunter_leads')
        .update({'status': status}).eq('id', leadId);
  }

  Future<Map<String, dynamic>> _invoke(
      String function, Map<String, dynamic> body) async {
    try {
      final data =
          (await _supabase.functions.invoke(function, body: body)).data;
      if (data is Map && data['success'] == true) {
        return data.cast<String, dynamic>();
      }
      throw HunterException('Unexpected response from $function');
    } on FunctionException catch (e) {
      final details = e.details;
      throw HunterException(
        _extractFunctionError(e),
        code: details is Map ? details['code'] as String? : null,
        statusCode: e.status,
        isRetryable: e.status >= 500 || e.status == 429,
      );
    } on HunterException {
      rethrow;
    } catch (e) {
      debugPrint('HUNTER ERROR: $e');
      throw const HunterException('No connection',
          code: 'offline', isRetryable: true);
    }
  }

  String _extractFunctionError(FunctionException e) {
    final details = e.details;
    if (details is Map) {
      final msg = details['error'] ?? details['message'];
      if (msg != null) return msg.toString();
    }
    if (e.status == 401 || e.status == 403) {
      return 'Session expired. Please sign in again.';
    }
    if (e.status == 404) {
      return 'Service not available. Please try again later.';
    }
    if (e.status == 429) {
      return 'Too many requests. Please wait a moment and retry.';
    }
    if (e.status >= 500) {
      return 'Server error (${e.status}). Please retry.';
    }
    return 'Request failed (${e.status}).';
  }

  List<String> _cleanList(List<String> items) =>
      items.map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
}
