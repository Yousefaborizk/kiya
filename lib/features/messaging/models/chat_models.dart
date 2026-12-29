import 'package:flutter/material.dart';

/// The two channels share one set of screens; only names and limits differ.
enum ChatChannel {
  whatsapp(
    conversations: 'whatsapp_conversations',
    messages: 'whatsapp_messages',
    contactColumn: 'customer_phone',
    color: Color(0xFF00A884),
    maxTextLength: 4096,
  ),
  facebook(
    conversations: 'facebook_conversations',
    messages: 'facebook_messages',
    contactColumn: 'psid',
    color: Color(0xFF1877F2),
    maxTextLength: 2000,
  );

  const ChatChannel({
    required this.conversations,
    required this.messages,
    required this.contactColumn,
    required this.color,
    required this.maxTextLength,
  });

  final String conversations;
  final String messages;
  final String contactColumn;
  final Color color;
  final int maxTextLength;
}

DateTime? _date(dynamic value) =>
    value == null ? null : DateTime.tryParse(value.toString())?.toLocal();

class ChatConversation {
  const ChatConversation({
    required this.channel,
    required this.id,
    required this.contactId,
    this.name,
    this.avatarUrl,
    this.preview,
    required this.lastMessageAt,
    this.lastInboundAt,
    this.assignedTo,
    this.unreadCount = 0,
    this.status = 'open',
  });

  factory ChatConversation.fromJson(
      ChatChannel channel, Map<String, dynamic> json) {
    return ChatConversation(
      channel: channel,
      id: json['id'] as String,
      contactId: (json[channel.contactColumn] ?? '').toString(),
      name: json['customer_name'] as String?,
      avatarUrl: json['customer_profile_pic'] as String?,
      preview: json['last_message_preview'] as String?,
      lastMessageAt: _date(json['last_message_at']) ??
          _date(json['created_at']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      lastInboundAt: _date(json['last_inbound_at']),
      assignedTo: json['assigned_to'] as String?,
      unreadCount: (json['unread_count'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? 'open',
    );
  }

  final ChatChannel channel;
  final String id;

  /// Phone number on WhatsApp, page-scoped user id on Messenger.
  final String contactId;
  final String? name;
  final String? avatarUrl;
  final String? preview;
  final DateTime lastMessageAt;
  final DateTime? lastInboundAt;
  final String? assignedTo;
  final int unreadCount;
  final String status;

  bool get isClosed => status == 'resolved';

  String get displayName {
    final n = name?.trim() ?? '';
    if (n.isNotEmpty && !n.contains('@')) return n;
    final contact = contactId.split('@').first;
    final isPhone = channel == ChatChannel.whatsapp &&
        RegExp(r'^\d{6,}$').hasMatch(contact);
    return isPhone ? '+$contact' : contact;
  }

  bool isLockedFor(String? userId) =>
      assignedTo != null && assignedTo != userId;

  /// Meta refuses ordinary replies 24 hours after the customer's last message.
  bool isReplyWindowClosed(DateTime now) =>
      lastInboundAt != null &&
      now.difference(lastInboundAt!) > const Duration(hours: 24);

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    return q.isEmpty ||
        displayName.toLowerCase().contains(q) ||
        contactId.toLowerCase().contains(q) ||
        (preview ?? '').toLowerCase().contains(q);
  }
}

class ChatAttachment {
  const ChatAttachment(
      {required this.type, required this.state, this.path, this.name, this.size});

  factory ChatAttachment.fromJson(Map<String, dynamic> json) => ChatAttachment(
        type: json['type'] as String? ?? 'file',
        state: json['state'] as String? ?? 'failed',
        path: json['path'] as String?,
        name: json['name'] as String?,
        size: (json['size'] as num?)?.toInt(),
      );

  /// image, video, audio or file.
  final String type;

  /// ready, pending (still being copied from Meta) or failed.
  final String state;
  final String? path;
  final String? name;
  final int? size;

  bool get isReady => state == 'ready' && path != null;
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.fromMe,
    required this.content,
    required this.timestamp,
    this.senderId,
    this.status,
    this.errorText,
    this.attachments = const [],
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final files = json['attachments'];
    return ChatMessage(
      id: json['id'] as String,
      fromMe: json['from_me'] == true,
      content: json['content'] as String? ?? '',
      timestamp: _date(json['timestamp']) ??
          _date(json['created_at']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      senderId: json['sender_id'] as String?,
      status: json['status'] as String?,
      errorText: json['error_text'] as String?,
      attachments: files is List
          ? files
              .whereType<Map>()
              .map((e) => ChatAttachment.fromJson(e.cast<String, dynamic>()))
              .toList()
          : const [],
    );
  }

  final String id;
  final bool fromMe;
  final String content;
  final DateTime timestamp;
  final String? senderId;

  /// sent, delivered, read or failed. Null on incoming and older messages.
  final String? status;
  final String? errorText;
  final List<ChatAttachment> attachments;
}

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;
