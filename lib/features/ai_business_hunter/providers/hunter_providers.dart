import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../crm/utils/crm_ui.dart';
import '../data/hunter_repository.dart';
import '../models/hunter_models.dart';

final hunterRepoProvider =
    Provider<HunterRepository>((ref) => HunterRepository());

final hunterJobsProvider = StreamProvider.autoDispose<List<HunterJob>>(
    (ref) => ref.watch(hunterRepoProvider).watchJobs());

final hunterLeadsProvider = StreamProvider.autoDispose
    .family<List<HunterLead>, String>(
        (ref, jobId) => ref.watch(hunterRepoProvider).watchLeads(jobId));

final hunterUsageProvider = FutureProvider.autoDispose<Map<String, dynamic>>(
    (ref) => ref.watch(hunterRepoProvider).usage());

const _knownErrors = {
  'daily_limit',
  'too_many_active',
  'not_allowed',
  'signed_out',
  'ai_quota',
  'offline',
};

String hunterError(Object error) {
  final code = error is HunterException ? error.code : null;
  return 'hunter_err_${_knownErrors.contains(code) ? code : 'other'}'.tr();
}

/// Runs [action]; shows the reason and returns false when it fails.
Future<bool> tryHunter(
    BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (e) {
    debugPrint('HUNTER ERROR: $e');
    if (context.mounted) {
      showCrmMessage(context, hunterError(e), isError: true);
    }
    return false;
  }
}
