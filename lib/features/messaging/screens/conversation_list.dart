import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../services/messaging_service.dart';

enum InboxFilter { open, mine, unassigned, unread, closed }

List<ChatConversation> filterConversations(List<ChatConversation> all,
    InboxFilter filter, String query, String? myId) {
  return all.where((c) {
    final visible = switch (filter) {
      InboxFilter.open => !c.isClosed,
      InboxFilter.mine => !c.isClosed && c.assignedTo == myId,
      InboxFilter.unassigned => !c.isClosed && c.assignedTo == null,
      InboxFilter.unread => c.unreadCount > 0,
      InboxFilter.closed => c.isClosed,
    };
    // A search looks everywhere, so a closed chat can still be found.
    return query.trim().isEmpty ? visible : c.matches(query);
  }).toList();
}

class ConversationList extends StatefulWidget {
  const ConversationList(
      {super.key,
      required this.channel,
      required this.chatBuilder,
      this.service});

  final ChatChannel channel;
  final Widget Function(ChatConversation) chatBuilder;

  /// Replaced in tests.
  final MessagingService? service;

  @override
  State<ConversationList> createState() => _ConversationListState();
}

class _ConversationListState extends State<ConversationList>
    with AutomaticKeepAliveClientMixin {
  late final _service = widget.service ?? MessagingService();
  final _search = TextEditingController();
  late Stream<List<ChatConversation>> _stream =
      _service.streamConversations(widget.channel);
  InboxFilter _filter = InboxFilter.open;
  Map<String, String> _agents = {};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _service.agentNames().then((v) {
      if (mounted) setState(() => _agents = v);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'inbox_search'.tr(),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'clear_filters'.tr(),
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(_search.clear),
                    ),
              contentPadding: EdgeInsets.zero,
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(30)),
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final f in InboxFilter.values)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: Text('inbox_filter_${f.name}'.tr()),
                    selected: _filter == f,
                    onSelected: (_) => setState(() => _filter = f),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<List<ChatConversation>>(
            stream: _stream,
            builder: (context, snap) {
              if (snap.hasError && !snap.hasData) {
                return _Message(
                  icon: Icons.cloud_off,
                  text: 'inbox_load_error'.tr(),
                  action: TextButton(
                    onPressed: () => setState(() =>
                        _stream = _service.streamConversations(widget.channel)),
                    child: Text('retry'.tr()),
                  ),
                );
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final items = filterConversations(
                  snap.data!, _filter, _search.text, _service.myId);
              if (items.isEmpty) {
                return _Message(
                  icon: Icons.chat_bubble_outline,
                  text: snap.data!.isEmpty
                      ? 'inbox_empty'.tr()
                      : 'inbox_no_results'.tr(),
                );
              }
              return ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, indent: 72),
                itemBuilder: (_, i) => _tile(items[i]),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _tile(ChatConversation c) {
    final color = widget.channel.color;
    final unread = c.unreadCount > 0;
    final now = DateTime.now();
    final assigned = c.assignedTo == null
        ? null
        : c.assignedTo == _service.myId
            ? 'inbox_assigned_to_me'.tr()
            : 'inbox_assigned_to'
                .tr(args: [_agents[c.assignedTo] ?? 'inbox_other_agent'.tr()]);
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.15),
        foregroundImage: c.avatarUrl == null ? null : NetworkImage(c.avatarUrl!),
        onForegroundImageError: c.avatarUrl == null ? null : (_, __) {},
        child: Icon(Icons.person, color: color),
      ),
      title: Text(c.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
              fontWeight: unread ? FontWeight.bold : FontWeight.w500)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(c.preview ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: unread ? FontWeight.bold : null)),
          if (assigned != null)
            Text(assigned, style: TextStyle(fontSize: 11, color: color)),
        ],
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
              DateFormat(isSameDay(c.lastMessageAt, now) ? 'hh:mm a' : 'dd/MM')
                  .format(c.lastMessageAt),
              style: const TextStyle(fontSize: 11)),
          if (unread)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Badge(
                  label: Text('${c.unreadCount}'), backgroundColor: color),
            ),
        ],
      ),
      onTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => widget.chatBuilder(c))),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});
  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: Theme.of(context).disabledColor),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center),
            if (action != null) action!,
          ],
        ),
      );
}
