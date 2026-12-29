import 'dart:async';
import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:mime/mime.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/api_config.dart';
import '../models/chat_models.dart';

/// An error whose text can be shown to the user as it is.
class MessagingException implements Exception {
  const MessagingException(this.message);
  final String message;
  @override
  String toString() => message;
}

class QuickReply {
  const QuickReply({required this.id, required this.body});
  final String? id; // null for the built-in ones
  final String body;
}

class MessagingService {
  MessagingService({SupabaseClient? client, http.Client? httpClient})
      : _client = client ?? Supabase.instance.client,
        _http = httpClient ?? http.Client();

  final SupabaseClient _client;
  final http.Client _http;

  static const _timeout = Duration(seconds: 30);
  static const _uploadTimeout = Duration(minutes: 2);

  String? get myId => _client.auth.currentUser?.id;

  // ── Reading ──────────────────────────────────────────────────────────────
  Stream<List<ChatConversation>> streamConversations(ChatChannel channel) =>
      _client
          .from(channel.conversations)
          .stream(primaryKey: ['id'])
          .order('last_message_at', ascending: false)
          .limit(500)
          .map((rows) =>
              rows.map((e) => ChatConversation.fromJson(channel, e)).toList());

  Stream<ChatConversation?> streamConversation(
          ChatChannel channel, String id) =>
      _client
          .from(channel.conversations)
          .stream(primaryKey: ['id'])
          .eq('id', id)
          .map((rows) => rows.isEmpty
              ? null
              : ChatConversation.fromJson(channel, rows.first));

  /// Newest first, so the latest messages always arrive however long the chat is.
  Stream<List<ChatMessage>> streamMessages(
          ChatChannel channel, String conversationId, int limit) =>
      _client
          .from(channel.messages)
          .stream(primaryKey: ['id'])
          .eq('conversation_id', conversationId)
          .order('timestamp', ascending: false)
          .limit(limit)
          .map((rows) => rows.map(ChatMessage.fromJson).toList());

  Stream<List<Map<String, dynamic>>> streamComments() => _client
      .from('social_comments')
      .stream(primaryKey: ['id'])
      .eq('platform', 'facebook')
      .order('created_at', ascending: false)
      .limit(200);

  /// Team members cannot read each other's profiles, so names come from here.
  Future<Map<String, String>> agentNames() async {
    try {
      return {
        for (final a in await agentStats())
          a['agent_id'].toString(): (a['agent_name'] ?? '').toString(),
      };
    } catch (e) {
      debugPrint('Agent names unavailable: $e');
      return {};
    }
  }

  Future<List<Map<String, dynamic>>> agentStats() async =>
      (await _client.rpc('get_agent_stats') as List)
          .cast<Map<String, dynamic>>();

  Future<bool> canTakeOver() async {
    try {
      final role = await _client.rpc('get_current_user_role');
      return const ['super_admin', 'admin', 'manager'].contains(role);
    } catch (_) {
      return false;
    }
  }

  // ── Conversation state ───────────────────────────────────────────────────
  Future<void> _update(ChatConversation c, Map<String, dynamic> values) =>
      _client.from(c.channel.conversations).update(values).eq('id', c.id);

  /// Takes the chat only if nobody else did in the meantime.
  Future<void> assignIfFree(ChatConversation c) async {
    if (myId == null || c.assignedTo != null) return;
    await _client
        .from(c.channel.conversations)
        .update({'assigned_to': myId})
        .eq('id', c.id)
        .isFilter('assigned_to', null);
  }

  Future<void> takeOver(ChatConversation c) =>
      _update(c, {'assigned_to': myId});

  Future<void> release(ChatConversation c) => _update(c, {'assigned_to': null});

  Future<void> setClosed(ChatConversation c, bool closed) =>
      _update(c, {'status': closed ? 'resolved' : 'open'});

  Future<void> markRead(ChatConversation c) async {
    if (c.unreadCount == 0) return;
    try {
      await _update(c, {'unread_count': 0});
    } catch (e) {
      debugPrint('Mark as read failed: $e');
    }
  }

  // ── Sending (through the gateway) ────────────────────────────────────────
  Future<Map<String, String>> _authHeaders() async {
    var session = _client.auth.currentSession;
    if (session != null && session.isExpired) {
      session = (await _client.auth.refreshSession()).session;
    }
    if (session == null) throw MessagingException('inbox_login_again'.tr());
    return {'Authorization': 'Bearer ${session.accessToken}'};
  }

  Future<Map<String, dynamic>> _run(
      Future<http.Response> Function(Map<String, String> auth) request,
      Duration timeout) async {
    final http.Response res;
    try {
      res = await request(await _authHeaders()).timeout(timeout);
    } on TimeoutException {
      throw MessagingException('inbox_timeout'.tr());
    } on http.ClientException {
      throw MessagingException('inbox_no_connection'.tr());
    }
    return parseGatewayResponse(res.statusCode, utf8.decode(res.bodyBytes, allowMalformed: true));
  }

  Future<Map<String, dynamic>> _postJson(Uri uri, Map<String, dynamic> body) =>
      _run(
          (auth) => _http.post(uri,
              headers: {...auth, 'Content-Type': 'application/json'},
              body: jsonEncode(body)),
          _timeout);

  Future<void> sendText(ChatConversation c, String text) => _postJson(
        c.channel == ChatChannel.whatsapp
            ? ApiConfig.whatsappSendUri
            : ApiConfig.facebookSendUri,
        {'phone': c.contactId, 'conversation_id': c.id, 'text': text},
      );

  /// Returns a warning to show, if the file went out but its caption did not.
  Future<String?> sendFile(
      ChatConversation c, String name, Uint8List bytes, String caption) async {
    final mime = lookupMimeType(name, headerBytes: bytes.take(32).toList()) ??
        'application/octet-stream';
    final body = await _run((auth) async {
      final request = http.MultipartRequest('POST', ApiConfig.mediaSendUri)
        ..headers.addAll(auth)
        ..fields.addAll({
          'channel': c.channel.name,
          'conversation_id': c.id,
          'caption': caption,
        })
        ..files.add(http.MultipartFile.fromBytes('file', bytes,
            filename: name, contentType: MediaType.parse(mime)));
      return http.Response.fromStream(await _http.send(request));
    }, _uploadTimeout);
    return body['warning'] as String?;
  }

  Future<void> replyToComment(String commentId, String text) => _postJson(
      ApiConfig.replyCommentUri, {'comment_id': commentId, 'text': text});

  Future<List<Map<String, dynamic>>> posts() async {
    final body = await _run(
        (auth) => _http.get(ApiConfig.postsUri, headers: auth), _timeout);
    return (body['data'] as List? ?? []).cast<Map<String, dynamic>>();
  }

  // ── Files ────────────────────────────────────────────────────────────────
  static final Map<String, Future<String>> _urls = {};

  /// Chat files are private; each link works for one hour.
  Future<String> fileUrl(String path) {
    final cached = _urls[path];
    if (cached != null) return cached;
    final url = _client.storage.from('chat-media').createSignedUrl(path, 3600);
    _urls[path] = url;
    url.then((_) {
      Timer(const Duration(minutes: 50), () => _urls.remove(path));
    }, onError: (Object _) {
      _urls.remove(path);
    });
    return url;
  }

  // ── Saved replies ────────────────────────────────────────────────────────
  Future<List<QuickReply>> quickReplies() async {
    final builtIn = [
      for (var i = 1; i <= 4; i++)
        QuickReply(id: null, body: 'inbox_quick_reply_$i'.tr()),
    ];
    try {
      final rows = await _client
          .from('chat_quick_replies')
          .select('id, body')
          .order('created_at');
      return [
        for (final r in rows)
          QuickReply(id: r['id'] as String, body: r['body'] as String),
        ...builtIn,
      ];
    } catch (e) {
      debugPrint('Saved replies unavailable: $e');
      return builtIn;
    }
  }

  Future<void> addQuickReply(String body) async {
    final membership = await _client
        .from('memberships')
        .select('org_id')
        .eq('user_id', myId!)
        .order('created_at', ascending: false)
        .limit(1)
        .single();
    await _client
        .from('chat_quick_replies')
        .insert({'org_id': membership['org_id'], 'body': body.trim()});
  }

  Future<void> deleteQuickReply(String id) =>
      _client.from('chat_quick_replies').delete().eq('id', id);
}

/// Returns the body of a successful answer or throws the gateway's own message.
Map<String, dynamic> parseGatewayResponse(int status, String text) {
  Map<String, dynamic> body = {};
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map<String, dynamic>) body = decoded;
  } catch (_) {
    // Not JSON, for example an error page from the host.
  }
  if (status == 200 && body['success'] != false) return body;
  final detail = body['detail'];
  if (detail is String && detail.isNotEmpty && status != 500) {
    throw MessagingException(detail);
  }
  throw MessagingException('inbox_send_failed'.tr(args: ['$status']));
}
