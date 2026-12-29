import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../messaging/models/chat_models.dart';
import '../../messaging/screens/conversation_list.dart';
import '../../messaging/services/messaging_service.dart';
import 'facebook_chat_screen.dart';

class FacebookInboxScreen extends StatelessWidget {
  const FacebookInboxScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          TabBar(
            tabs: [
              Tab(text: 'inbox_tab_messages'.tr(), icon: const Icon(Icons.message)),
              Tab(text: 'inbox_tab_comments'.tr(), icon: const Icon(Icons.comment)),
              Tab(text: 'inbox_tab_posts'.tr(), icon: const Icon(Icons.post_add)),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                ConversationList(
                  channel: ChatChannel.facebook,
                  chatBuilder: (c) => FacebookChatScreen(conversation: c),
                ),
                const _CommentsTab(),
                const _PostsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentsTab extends StatefulWidget {
  const _CommentsTab();
  @override
  State<_CommentsTab> createState() => _CommentsTabState();
}

class _CommentsTabState extends State<_CommentsTab> {
  final _service = MessagingService();
  late final Stream<List<Map<String, dynamic>>> _comments =
      _service.streamComments();

  Future<void> _reply(Map<String, dynamic> comment) async {
    final messenger = ScaffoldMessenger.of(context);
    final text = await showDialog<String>(
      context: context,
      builder: (_) =>
          _ReplyDialog(name: comment['sender_name'] ?? 'inbox_user'.tr()),
    );
    if (text == null || text.isEmpty) return;
    String result;
    try {
      await _service.replyToComment(comment['comment_id'] as String, text);
      result = 'inbox_replied'.tr();
    } on MessagingException catch (e) {
      result = e.message;
    } catch (e) {
      debugPrint('Comment reply failed: $e');
      result = 'inbox_action_failed'.tr();
    }
    messenger.showSnackBar(SnackBar(content: Text(result)));
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _comments,
      builder: (context, snap) {
        if (snap.hasError && !snap.hasData) {
          return Center(child: Text('inbox_load_error'.tr()));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.data!.isEmpty) {
          return Center(child: Text('inbox_no_comments'.tr()));
        }
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final c in snap.data!)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.facebook, color: Color(0xFF1877F2)),
                  title: Text(c['sender_name'] ?? 'inbox_user'.tr()),
                  subtitle: Text(c['content'] ?? ''),
                  trailing: c['is_replied'] == true
                      ? Tooltip(
                          message: 'inbox_replied'.tr(),
                          child: const Icon(Icons.check_circle,
                              color: Colors.green))
                      : TextButton(
                          onPressed: () => _reply(c),
                          child: Text('inbox_reply'.tr())),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ReplyDialog extends StatefulWidget {
  const _ReplyDialog({required this.name});
  final String name;
  @override
  State<_ReplyDialog> createState() => _ReplyDialogState();
}

class _ReplyDialogState extends State<_ReplyDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('inbox_reply_to'.tr(args: [widget.name])),
        content: TextField(
            controller: _text, autofocus: true, minLines: 2, maxLines: 5),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('cancel'.tr())),
          FilledButton(
              onPressed: () => Navigator.pop(context, _text.text.trim()),
              child: Text('inbox_send'.tr())),
        ],
      );
}

class _PostsTab extends StatefulWidget {
  const _PostsTab();
  @override
  State<_PostsTab> createState() => _PostsTabState();
}

class _PostsTabState extends State<_PostsTab> {
  final _service = MessagingService();
  late Future<List<Map<String, dynamic>>> _posts = _service.posts();

  Future<void> _reload() async {
    final next = _service.posts();
    setState(() {
      _posts = next;
    });
    await next.then((_) {}, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _posts,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError || snap.data!.isEmpty) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(snap.hasError
                  ? (snap.error is MessagingException
                      ? '${snap.error}'
                      : 'inbox_load_error'.tr())
                  : 'inbox_no_posts'.tr()),
              TextButton(onPressed: _reload, child: Text('retry'.tr())),
            ]),
          );
        }
        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [for (final p in snap.data!) _card(p)],
          ),
        );
      },
    );
  }

  Widget _card(Map<String, dynamic> post) {
    final date = DateTime.tryParse('${post['created_time']}')?.toLocal();
    final link = Uri.tryParse('${post['permalink_url'] ?? ''}');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: link == null || !link.isScheme('https')
            ? null
            : () => launchUrl(link, mode: LaunchMode.externalApplication),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (date != null)
                    Text(DateFormat('dd/MM/yyyy').format(date),
                        style: const TextStyle(fontSize: 12)),
                  Text(post['message'] ?? ''),
                ],
              ),
            ),
            if (post['full_picture'] != null)
              Image.network(post['full_picture'],
                  height: 260,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox()),
          ],
        ),
      ),
    );
  }
}
