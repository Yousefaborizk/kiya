import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../widgets/shared/app_bar_actions.dart';
import '../../../widgets/shared/app_shell.dart';
import '../data/crm_service.dart';
import '../models/crm_models.dart';
import '../providers/crm_providers.dart';
import '../utils/crm_ui.dart';
import '../widgets/convert_dialog.dart';

/// Found companies and conversations that are not customers yet.
class LeadsScreen extends ConsumerStatefulWidget {
  const LeadsScreen({super.key});

  @override
  ConsumerState<LeadsScreen> createState() => _LeadsScreenState();
}

class _LeadsScreenState extends ConsumerState<LeadsScreen> {
  Timer? _debounce;
  String _search = '';

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppShell(
        currentRoute: '/crm/leads',
        child: DefaultTabController(
          length: LeadSource.values.length,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              title: Text('nav_crm_leads'.tr()),
              automaticallyImplyLeading: false,
              leading: MediaQuery.of(context).size.width < 900
                  ? IconButton(
                      icon: const Icon(Icons.menu),
                      onPressed: () => openAppDrawer(context),
                    )
                  : null,
              actions: [
                IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: 'refresh'.tr(),
                  onPressed: () => ref.invalidate(crmLeadsProvider),
                ),
                const AppBarActions(),
              ],
              bottom: TabBar(tabs: [
                for (final s in LeadSource.values)
                  Tab(text: 'crm_source_${s.name}'.tr()),
              ]),
            ),
            body: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: TextField(
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'crm_search_leads'.tr(),
                        prefixIcon: const Icon(Icons.search, size: 20),
                      ),
                      onChanged: (v) {
                        _debounce?.cancel();
                        _debounce = Timer(const Duration(milliseconds: 400),
                            () => setState(() => _search = v.trim()));
                      },
                    ),
                  ),
                ),
                Expanded(
                  child: TabBarView(children: [
                    for (final s in LeadSource.values)
                      _LeadList(query: (source: s, search: _search)),
                  ]),
                ),
              ],
            ),
          ),
        ),
      );
}

class _LeadList extends ConsumerWidget {
  final LeadQuery query;
  const _LeadList({required this.query});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = ref.watch(crmCanEditProvider);
    return ref.watch(crmLeadsProvider(query)).when(
          skipLoadingOnRefresh: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => CrmErrorView(
              error: e, onRetry: () => ref.invalidate(crmLeadsProvider(query))),
          data: (leads) => leads.isEmpty
              ? Center(child: Text('crm_no_leads'.tr()))
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      itemCount: leads.length + 1,
                      itemBuilder: (context, i) => i < leads.length
                          ? _tile(context, leads[i], canEdit)
                          : leads.length < CrmService.leadLimit
                              ? const SizedBox.shrink()
                              : Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Text(
                                    'crm_leads_limit'
                                        .tr(args: ['${CrmService.leadLimit}']),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: mutedText(context)),
                                  ),
                                ),
                    ),
                  ),
                ),
        );
  }

  Widget _tile(BuildContext context, CrmLead lead, bool canEdit) {
    final score = lead.score;
    final color = score == null
        ? AppColors.info
        : score >= 60
            ? AppColors.success
            : score >= 40
                ? AppColors.warning
                : AppColors.textSecondaryDark;
    final facts = [
      if (lead.phone != null) lead.phone!,
      if (lead.country != null) lead.country!,
      if (lead.website != null) lead.website!,
      if (lead.lastActivity != null) formatDay(lead.lastActivity!),
    ].join('  •  ');

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.15),
          child: score == null
              ? Icon(sourceIcon(lead.source.name), color: color, size: 20)
              : Text('$score',
                  style: TextStyle(color: color, fontWeight: FontWeight.bold)),
        ),
        title: Text(lead.name,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (lead.details != null)
              Text(lead.details!, maxLines: 2, overflow: TextOverflow.ellipsis),
            Text(facts,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: mutedText(context))),
          ],
        ),
        trailing: canEdit
            ? IconButton(
                icon: const Icon(Icons.person_add_alt_1),
                tooltip: 'crm_convert'.tr(),
                onPressed: () => showConvertDialog(context, lead),
              )
            : null,
      ),
    );
  }
}
