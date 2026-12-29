import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../services/messaging_service.dart';

/// Lets the user pick a saved reply, or add and delete the team's own ones.
Future<String?> showQuickReplies(
        BuildContext context, MessagingService service, bool canDelete) =>
    showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _QuickReplies(service: service, canDelete: canDelete),
    );

class _QuickReplies extends StatefulWidget {
  const _QuickReplies({required this.service, required this.canDelete});
  final MessagingService service;
  final bool canDelete;

  @override
  State<_QuickReplies> createState() => _QuickRepliesState();
}

class _QuickRepliesState extends State<_QuickReplies> {
  final _newReply = TextEditingController();
  late Future<List<QuickReply>> _replies = widget.service.quickReplies();
  String? _error;

  @override
  void dispose() {
    _newReply.dispose();
    super.dispose();
  }

  Future<void> _change(Future<void> Function() action) async {
    try {
      await action();
      if (!mounted) return;
      setState(() {
        _error = null;
        _replies = widget.service.quickReplies();
      });
    } catch (e) {
      debugPrint('Saved reply change failed: $e');
      if (mounted) setState(() => _error = 'inbox_action_failed'.tr());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('inbox_quick_replies'.tr(),
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Flexible(
            child: FutureBuilder<List<QuickReply>>(
              future: _replies,
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                return ListView(
                  shrinkWrap: true,
                  children: [
                    for (final r in snap.data!)
                      ListTile(
                        leading: const Icon(Icons.flash_on, color: Colors.amber),
                        title: Text(r.body),
                        onTap: () => Navigator.pop(context, r.body),
                        trailing: r.id == null || !widget.canDelete
                            ? null
                            : IconButton(
                                tooltip: 'delete'.tr(),
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => _change(
                                    () => widget.service.deleteQuickReply(r.id!)),
                              ),
                      ),
                  ],
                );
              },
            ),
          ),
          if (_error != null)
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          TextField(
            controller: _newReply,
            maxLength: 1000,
            minLines: 1,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'inbox_quick_reply_new'.tr(),
              suffixIcon: IconButton(
                tooltip: 'add'.tr(),
                icon: const Icon(Icons.add),
                onPressed: () {
                  final text = _newReply.text.trim();
                  if (text.isEmpty) return;
                  _change(() async {
                    await widget.service.addQuickReply(text);
                    _newReply.clear();
                  });
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
