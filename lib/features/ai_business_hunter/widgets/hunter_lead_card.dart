import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';
import '../../crm/models/crm_models.dart';
import '../../crm/utils/crm_ui.dart';
import '../../crm/widgets/convert_dialog.dart';
import '../models/hunter_models.dart';
import '../providers/hunter_providers.dart';

/// Opens WhatsApp with [message] ready to send. The user presses send.
Uri whatsAppLink(String number, String? message) => Uri.https(
    'wa.me',
    '/${number.replaceAll(RegExp(r'\D'), '')}',
    message == null ? null : {'text': message});

/// An email with [message] ready to send.
Uri emailLink(String address, String? message) => Uri(
    scheme: 'mailto',
    path: address,
    // Mail apps show "+" as it is, so spaces have to be %20.
    query: message == null ? null : 'body=${Uri.encodeComponent(message)}');

class HunterLeadCard extends ConsumerStatefulWidget {
  final HunterLead lead;
  const HunterLeadCard({super.key, required this.lead});

  @override
  ConsumerState<HunterLeadCard> createState() => _HunterLeadCardState();
}

class _HunterLeadCardState extends ConsumerState<HunterLeadCard> {
  bool _writing = false;

  HunterLead get lead => widget.lead;

  Color get _color => !lead.isScored
      ? AppColors.textSecondaryDark
      : switch (lead.scoreTier) {
          'hot' => AppColors.success,
          'warm' => AppColors.info,
          'cold' => AppColors.warning,
          _ => AppColors.textSecondaryDark,
        };

  Future<void> _setStatus(String status) => tryHunter(context,
      () => ref.read(hunterRepoProvider).updateLeadStatus(lead.id, status));

  Future<void> _open(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  /// Opens the message in WhatsApp or email and notes that contact was made.
  Future<void> _contact(Uri uri) async {
    final before = lead.status;
    await _open(uri);
    if (!mounted || before == 'contacted') return;
    final repo = ref.read(hunterRepoProvider);
    if (!await tryHunter(
        context, () => repo.updateLeadStatus(lead.id, 'contacted'))) {
      return;
    }
    if (!mounted) return;
    showCrmMessage(
      context,
      'hunter_marked_contacted'.tr(),
      action: SnackBarAction(
        label: 'hunter_undo'.tr(),
        textColor: Colors.white,
        onPressed: () => repo.updateLeadStatus(lead.id, before),
      ),
    );
  }

  Future<void> _write(String language) async {
    setState(() => _writing = true);
    await tryHunter(
        context,
        () => ref.read(hunterRepoProvider).writeMessage(lead.id,
            language: language == 'auto' ? null : language));
    if (mounted) setState(() => _writing = false);
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 12, color: mutedText(context));
    final site = lead.website ?? lead.sourceUrl;
    final host = Uri.tryParse(site)?.host.replaceFirst('www.', '') ?? site;
    final number = lead.whatsappNumber;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Tooltip(
                  message: lead.isScored ? '' : 'hunter_not_scored'.tr(),
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: _color.withValues(alpha: 0.15),
                    child: Text(lead.isScored ? '${lead.score}' : '–',
                        style: TextStyle(
                            color: _color, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(lead.companyName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (hunterTypeKeys.contains(lead.companyType))
                            CrmBadge(
                                text: 'hunter_type_${lead.companyType}'.tr(),
                                color: AppColors.info),
                          if (lead.status == 'contacted')
                            CrmBadge(
                                text: 'hunter_contacted'.tr(),
                                color: AppColors.success),
                          if (lead.country != null)
                            Text(lead.country!, style: muted),
                          InkWell(
                            onTap: () => _open(Uri.parse(site)),
                            child: Text(host,
                                style: const TextStyle(
                                    fontSize: 12, color: AppColors.info)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: Icon(
                      lead.status == 'saved'
                          ? Icons.bookmark
                          : Icons.bookmark_border,
                      color:
                          lead.status == 'saved' ? AppColors.secondary : null),
                  tooltip:
                      (lead.status == 'saved' ? 'hunter_saved' : 'hunter_save')
                          .tr(),
                  onPressed: () =>
                      _setStatus(lead.status == 'saved' ? 'new' : 'saved'),
                ),
                IconButton(
                  icon: Icon(lead.isIgnored
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined),
                  tooltip:
                      (lead.isIgnored ? 'hunter_unhide' : 'hunter_hide').tr(),
                  onPressed: () =>
                      _setStatus(lead.isIgnored ? 'new' : 'ignored'),
                ),
              ],
            ),
            if (lead.description ?? lead.sourceSnippet case final about?) ...[
              const SizedBox(height: 8),
              Text(about, maxLines: 3, overflow: TextOverflow.ellipsis),
            ],
            for (final reason in lead.scoreReasons.take(3))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• $reason', style: muted),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (number != null)
                  _action(
                      Icons.chat,
                      'hunter_whatsapp',
                      AppColors.success,
                      () =>
                          _contact(whatsAppLink(number, lead.outreachMessage)),
                      tooltip: number),
                if (lead.email != null)
                  _action(
                      Icons.mail_outline,
                      'hunter_send_email',
                      AppColors.info,
                      () => _contact(
                          emailLink(lead.email!, lead.outreachMessage)),
                      tooltip: lead.email!),
                if (lead.phone != null)
                  _action(Icons.call_outlined, 'hunter_call', AppColors.info,
                      () => _open(Uri(scheme: 'tel', path: lead.phone)),
                      tooltip: lead.phone!),
                LeadCustomerButton(
                  customerId: lead.customerId,
                  lead: CrmLead(
                    source: LeadSource.hunter,
                    id: lead.id,
                    name: lead.companyName,
                    phone: number ?? lead.phone,
                    email: lead.email,
                    website: lead.website,
                    country: lead.country,
                    details: lead.description,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _message(context),
          ],
        ),
      ),
    );
  }

  Widget _action(IconData icon, String label, Color color, VoidCallback onTap,
          {required String tooltip}) =>
      Tooltip(
        message: '\u2066$tooltip\u2069',
        child: OutlinedButton.icon(
          onPressed: onTap,
          icon: Icon(icon, size: 16, color: color),
          label: Text(label.tr()),
          style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
        ),
      );

  Widget _message(BuildContext context) {
    final write = PopupMenuButton<String>(
      enabled: !_writing,
      onSelected: _write,
      itemBuilder: (_) => [
        PopupMenuItem(value: 'auto', child: Text('hunter_lang_auto'.tr())),
        const PopupMenuItem(value: 'ar', child: Text('العربية')),
        const PopupMenuItem(value: 'en', child: Text('English')),
        const PopupMenuItem(value: 'zh', child: Text('中文')),
      ],
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _writing
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome,
                    size: 16, color: AppColors.secondary),
            const SizedBox(width: 6),
            Text(
                (lead.hasMessage ? 'hunter_rewrite' : 'hunter_write_message')
                    .tr(),
                style: const TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
    if (!lead.hasMessage) return write;
    final message = lead.outreachMessage!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.secondary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.secondary.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('hunter_draft_prefix'.tr(),
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.bold)),
              ),
              write,
              IconButton(
                icon: const Icon(Icons.copy, size: 16),
                tooltip: 'hunter_copied'.tr(),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: message));
                  showCrmMessage(context, 'hunter_copied'.tr());
                },
              ),
            ],
          ),
          // The message has its own direction, whatever the app's language is.
          SizedBox(
            width: double.infinity,
            child: SelectableText(
              message,
              textDirection: Bidi.detectRtlDirectionality(message)
                  ? ui.TextDirection.rtl
                  : ui.TextDirection.ltr,
              style: const TextStyle(fontSize: 13, height: 1.6),
            ),
          ),
        ],
      ),
    );
  }
}

const hunterTypeKeys = {
  'importer',
  'distributor',
  'wholesaler',
  'retailer',
  'contractor',
  'service',
  'end_user',
  'manufacturer',
};
