import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/crm_models.dart';
import '../providers/crm_providers.dart';
import '../utils/crm_ui.dart';

/// Moves [deal] to [stage], asking for the reason when it is lost.
/// Returns false when the user cancels or the change fails.
Future<bool> moveDeal(
    BuildContext context, WidgetRef ref, CrmDeal deal, CrmStage stage) async {
  if (deal.stageId == stage.id) return false;
  String? reason;
  if (stage.isLost) {
    reason = await showDialog<String>(
        context: context, builder: (_) => const _LostReasonDialog());
    if (reason == null || !context.mounted) return false;
  }
  final service = ref.read(crmServiceProvider);
  final ok = await tryCrm(
      context,
      () => service.moveDeal(deal.id, stage.id,
          lostReason: reason == '' ? null : reason));
  if (context.mounted) refreshCrm(ref);
  return ok;
}

class _LostReasonDialog extends StatefulWidget {
  const _LostReasonDialog();

  @override
  State<_LostReasonDialog> createState() => _LostReasonDialogState();
}

class _LostReasonDialogState extends State<_LostReasonDialog> {
  static const _reasons = ['price', 'competitor', 'no_reply', 'timing'];
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('crm_lost_title'.tr()),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in _reasons)
                    ActionChip(
                      label: Text('crm_lost_$r'.tr()),
                      onPressed: () => _text.text = 'crm_lost_$r'.tr(),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _text,
                maxLines: 2,
                decoration: InputDecoration(hintText: 'crm_lost_hint'.tr()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('cancel'.tr())),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, _text.text.trim()),
              child: Text('save'.tr())),
        ],
      );
}
