import 'dart:async';

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/chat_models.dart';
import '../services/messaging_service.dart';
import '../widgets/message_bubble.dart';
import '../widgets/quick_replies_sheet.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.conversation,
    this.extraActions = const [],
    this.service,
  });

  final ChatConversation conversation;

  /// Buttons other features add to the app bar.
  final List<Widget> extraActions;

  /// Replaced in tests.
  final MessagingService? service;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  static const _pageSize = 60;
  static const _maxFileBytes = 25 * 1024 * 1024;

  late final _service = widget.service ?? MessagingService();
  final _text = TextEditingController();
  final _scroll = ScrollController();

  late ChatConversation _conversation = widget.conversation;
  StreamSubscription<ChatConversation?>? _conversationSub;
  late Stream<List<ChatMessage>> _messages;
  int _limit = _pageSize;
  int _loaded = 0;
  Map<String, String> _agents = {};
  bool _canTakeOver = false;
  bool _sending = false;
  PlatformFile? _file;

  @override
  void initState() {
    super.initState();
    _listenToMessages();
    _scroll.addListener(_loadOlder);
    _service.markRead(_conversation);
    _conversationSub = _service
        .streamConversation(_conversation.channel, _conversation.id)
        .listen((c) {
      if (c == null || !mounted) return;
      setState(() => _conversation = c);
      _service.markRead(c);
    }, onError: (Object e) => debugPrint('Conversation updates stopped: $e'));
    _service.agentNames().then((v) {
      if (mounted) setState(() => _agents = v);
    });
    _service.canTakeOver().then((v) {
      if (mounted) setState(() => _canTakeOver = v);
    });
  }

  @override
  void dispose() {
    _conversationSub?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _listenToMessages() => _messages = _service.streamMessages(
      _conversation.channel, _conversation.id, _limit);

  void _loadOlder() {
    if (_loaded < _limit ||
        _scroll.position.pixels < _scroll.position.maxScrollExtent - 200) {
      return;
    }
    setState(() {
      _limit += _pageSize;
      _listenToMessages();
    });
  }

  void _show(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? Theme.of(context).colorScheme.error : null,
    ));
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    final file = result?.files.firstOrNull;
    if (file == null || !mounted) return;
    if (file.bytes == null || file.size > _maxFileBytes) {
      _show('inbox_file_too_big'.tr(), error: true);
      return;
    }
    setState(() => _file = file);
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    final file = _file;
    if (_sending || (text.isEmpty && file == null)) return;
    setState(() => _sending = true);
    try {
      await _service.assignIfFree(_conversation);
      if (file != null) {
        final warning = await _service.sendFile(
            _conversation, file.name, file.bytes!, text);
        if (warning != null) _show(warning, error: true);
      } else {
        await _service.sendText(_conversation, text);
      }
      if (!mounted) return;
      // Cleared only once it is really out, so a failure never loses the text.
      _text.clear();
      setState(() => _file = null);
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } on MessagingException catch (e) {
      _show(e.message, error: true);
    } catch (e) {
      debugPrint('Send failed: $e');
      _show('inbox_action_failed'.tr(), error: true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      debugPrint('Conversation update failed: $e');
      _show('inbox_action_failed'.tr(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _conversation;
    final locked = c.isLockedFor(_service.myId);
    final agent = _agents[c.assignedTo] ?? 'inbox_other_agent'.tr();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(c.displayName,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            Text(
              c.assignedTo == null
                  ? 'inbox_unassigned'.tr()
                  : locked
                      ? 'inbox_assigned_to'.tr(args: [agent])
                      : 'inbox_assigned_to_me'.tr(),
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
        actions: [
          ...widget.extraActions,
          PopupMenuButton<Future<void> Function()>(
            tooltip: 'inbox_options'.tr(),
            onSelected: _act,
            itemBuilder: (_) => [
              PopupMenuItem(
                value: () => _service.setClosed(c, !c.isClosed),
                child: Text(
                    c.isClosed ? 'inbox_reopen'.tr() : 'inbox_close'.tr()),
              ),
              if (c.assignedTo == _service.myId)
                PopupMenuItem(
                  value: () => _service.release(c),
                  child: Text('inbox_release'.tr()),
                )
              else if (c.assignedTo == null || _canTakeOver)
                PopupMenuItem(
                  value: () => _service.takeOver(c),
                  child: Text('inbox_take'.tr()),
                ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _buildMessages()),
          if (locked)
            _Notice(Icons.lock_outline, 'inbox_locked'.tr(args: [agent]))
          else ...[
            if (c.isReplyWindowClosed(DateTime.now()))
              _Notice(Icons.schedule, 'inbox_window_closed'.tr()),
            _buildComposer(c),
          ],
        ],
      ),
    );
  }

  Widget _buildMessages() {
    return StreamBuilder<List<ChatMessage>>(
      stream: _messages,
      builder: (context, snap) {
        if (snap.hasError && !snap.hasData) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('inbox_load_error'.tr()),
              TextButton(
                  onPressed: () => setState(_listenToMessages),
                  child: Text('retry'.tr())),
            ]),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final messages = snap.data!;
        _loaded = messages.length;
        if (messages.isEmpty) {
          return Center(child: Text('inbox_no_messages'.tr()));
        }
        return ListView.builder(
          controller: _scroll,
          reverse: true,
          padding: const EdgeInsets.all(16),
          itemCount: messages.length,
          itemBuilder: (context, i) {
            final m = messages[i];
            final firstOfDay = i == messages.length - 1 ||
                !isSameDay(m.timestamp, messages[i + 1].timestamp);
            return Column(
              children: [
                if (firstOfDay) _DateChip(m.timestamp),
                MessageBubble(
                  key: ValueKey(m.id),
                  message: m,
                  color: _conversation.channel.color,
                  service: _service,
                  senderName: m.fromMe && m.senderId != _service.myId
                      ? _agents[m.senderId]
                      : null,
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildComposer(ChatConversation c) {
    final color = c.channel.color;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_file != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: InputChip(
                  avatar: const Icon(Icons.attach_file, size: 18),
                  label: Text('${_file!.name} (${formatFileSize(_file!.size)})',
                      overflow: TextOverflow.ellipsis),
                  onDeleted:
                      _sending ? null : () => setState(() => _file = null),
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'inbox_quick_replies'.tr(),
                  icon: const Icon(Icons.flash_on, color: Colors.amber),
                  onPressed: _sending
                      ? null
                      : () async {
                          final reply = await showQuickReplies(
                              context, _service, _canTakeOver);
                          if (reply != null) _text.text = reply;
                        },
                ),
                IconButton(
                  tooltip: 'inbox_attach'.tr(),
                  icon: const Icon(Icons.attach_file),
                  onPressed: _sending ? null : _pickFile,
                ),
                Expanded(
                  child: TextField(
                    controller: _text,
                    enabled: !_sending,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: c.channel.maxTextLength,
                    buildCounter: (_,
                            {required currentLength,
                            required isFocused,
                            maxLength}) =>
                        null,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: 'inbox_write'.tr(),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'inbox_send'.tr(),
                  style: IconButton.styleFrom(backgroundColor: color),
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send, color: Colors.white, size: 20),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      color: scheme.error.withValues(alpha: 0.1),
      child: Row(children: [
        Icon(icon, size: 18, color: scheme.error),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ]),
    );
  }
}

class _DateChip extends StatelessWidget {
  const _DateChip(this.date);
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final label = isSameDay(date, now)
        ? 'inbox_today'.tr()
        : isSameDay(date, DateTime(now.year, now.month, now.day - 1))
            ? 'inbox_yesterday'.tr()
            : DateFormat('dd/MM/yyyy').format(date);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Chip(
          label: Text(label, style: const TextStyle(fontSize: 12)),
          visualDensity: VisualDensity.compact),
    );
  }
}
