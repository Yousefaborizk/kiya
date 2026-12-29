import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/access/app_access.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/storage_files.dart';
import '../../data/services/employee_service.dart';
import '../../providers/current_role_provider.dart';
import '../../providers/employee_provider.dart';
import '../../providers/service_providers.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/shared/page_parts.dart';

const _documentTypes = [
  'national_id',
  'contract',
  'certificate',
  'insurance',
  'medical',
  'other',
];

final employeeDocumentsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, id) =>
        ref.watch(employeeServiceProvider).getEmployeeDocuments(id));

class EmployeeDocumentsScreen extends ConsumerWidget {
  final String employeeId;
  const EmployeeDocumentsScreen({super.key, required this.employeeId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name =
        ref.watch(employeeByIdProvider(employeeId)).valueOrNull?.fullName;
    return AppPage(
      route: '/employees',
      title: name == null ? 'documents'.tr() : 'documents_of'.tr(args: [name]),
      body: PageColumn(
        children: [EmployeeDocumentsCard(employeeId: employeeId)],
      ),
    );
  }
}

/// The employee's files, with upload and delete for an admin.
class EmployeeDocumentsCard extends ConsumerWidget {
  final String employeeId;
  const EmployeeDocumentsCard({super.key, required this.employeeId});

  Future<void> _open(BuildContext context, WidgetRef ref, String path) async {
    try {
      final url = await ref.read(employeeServiceProvider).getDocumentLink(path);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (context.mounted) showMessage(context, errorText(e), isError: true);
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    Map<String, dynamic> doc,
  ) async {
    final confirmed = await confirmAction(
      context,
      title: 'confirm_delete'.tr(),
      message: 'document_delete_confirm'.tr(args: [doc['title'] as String]),
      action: 'delete'.tr(),
    );
    if (!confirmed) return;
    try {
      await ref
          .read(employeeServiceProvider)
          .deleteDocument(doc['id'] as String, doc['file_url'] as String);
      ref.invalidate(employeeDocumentsProvider(employeeId));
    } catch (e) {
      if (context.mounted) showMessage(context, errorText(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = ref.watch(canProvider(AppAction.manageEmployees));
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    return SectionCard(
      title: 'documents'.tr(),
      trailing: canEdit
          ? TextButton.icon(
              onPressed: () async {
                final saved = await showDialog<bool>(
                  context: context,
                  builder: (_) => _UploadDialog(employeeId: employeeId),
                );
                if (saved == true) {
                  ref.invalidate(employeeDocumentsProvider(employeeId));
                }
              },
              icon: const Icon(Icons.upload, size: 18),
              label: Text('upload_document'.tr()),
            )
          : null,
      child: ref.watch(employeeDocumentsProvider(employeeId)).when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text(errorText(e)),
            data: (docs) => docs.isEmpty
                ? EmptyStateWidget(
                    icon: Icons.folder_open_outlined,
                    title: 'no_documents'.tr())
                : Column(
                    children: [
                      for (final d in docs)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            extensionOf(d['file_url'] as String) == 'pdf'
                                ? Icons.picture_as_pdf_outlined
                                : Icons.insert_drive_file_outlined,
                            color: AppColors.secondary,
                          ),
                          title: Text(d['title'] as String),
                          subtitle: Text(
                            [
                              'doc_${d['document_type']}'.tr(),
                              if (d['expiry_date'] != null)
                                'doc_expires'
                                    .tr(args: [d['expiry_date'] as String]),
                            ].join('  •  '),
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                          onTap: () =>
                              _open(context, ref, d['file_url'] as String),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ..._expiry(d['expiry_date'] as String?),
                              if (canEdit)
                                IconButton(
                                  icon: const Icon(Icons.delete_outline,
                                      size: 20),
                                  tooltip: 'delete'.tr(),
                                  onPressed: () => _delete(context, ref, d),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
    );
  }

  List<Widget> _expiry(String? date) {
    if (date == null) return const [];
    final days = DateTime.parse(date).difference(DateTime.now()).inDays;
    if (days >= 30) return const [];
    final expired = DateTime.parse(date)
        .isBefore(DateTime.now().subtract(const Duration(days: 1)));
    return [
      StatusChip(
        label: (expired ? 'doc_expired' : 'doc_expires_soon').tr(),
        color: expired ? AppColors.error : AppColors.warning,
      ),
    ];
  }
}

class _UploadDialog extends ConsumerStatefulWidget {
  final String employeeId;
  const _UploadDialog({required this.employeeId});

  @override
  ConsumerState<_UploadDialog> createState() => _UploadDialogState();
}

class _UploadDialogState extends ConsumerState<_UploadDialog> {
  final _title = TextEditingController();
  String _type = _documentTypes.first;
  DateTime? _expiry;
  PlatformFile? _file;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: EmployeeService.documentTypes.keys.toList(),
      withData: true,
    );
    final file = result?.files.firstOrNull;
    if (file == null || !mounted) return;
    setState(() {
      _file = file;
      _error = null;
      if (_title.text.isEmpty) {
        _title.text = file.name.replaceAll(RegExp(r'\.\w+$'), '');
      }
    });
  }

  Future<void> _save() async {
    final file = _file;
    final problem = file?.bytes == null
        ? 'doc_choose_file'
        : file!.size > EmployeeService.maxDocumentBytes
            ? 'err_file_too_big'
            : _title.text.trim().isEmpty
                ? 'doc_title_required'
                : null;
    if (problem != null) {
      setState(() => _error = problem.tr());
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(employeeServiceProvider).uploadDocument(
            employeeId: widget.employeeId,
            bytes: file!.bytes!,
            fileName: file.name,
            documentType: _type,
            title: _title.text.trim(),
            expiryDate: _expiry,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('upload_document'.tr()),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: _saving ? null : _pick,
                icon: const Icon(Icons.attach_file),
                label: Text(_file?.name ?? 'doc_choose_file'.tr(),
                    overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(height: 4),
              Text('doc_file_hint'.tr(),
                  style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 16),
              TextField(
                controller: _title,
                decoration: InputDecoration(labelText: 'doc_title'.tr()),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: InputDecoration(labelText: 'doc_type'.tr()),
                items: [
                  for (final t in _documentTypes)
                    DropdownMenuItem(value: t, child: Text('doc_$t'.tr())),
                ],
                onChanged: (v) => _type = v ?? _type,
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _expiry ?? DateTime.now(),
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (picked != null) setState(() => _expiry = picked);
                },
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(_expiry == null
                    ? 'doc_expiry_add'.tr()
                    : 'doc_expires'.tr(args: [formatDate(_expiry!)])),
              ),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: AppColors.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text('cancel'.tr()),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: Text((_saving ? 'uploading' : 'save').tr()),
        ),
      ],
    );
  }
}
