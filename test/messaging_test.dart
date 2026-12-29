import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:si_exporter_os/features/messaging/models/chat_models.dart';
import 'package:si_exporter_os/features/messaging/screens/chat_screen.dart';
import 'package:si_exporter_os/features/messaging/screens/conversation_list.dart';
import 'package:si_exporter_os/features/messaging/services/messaging_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

ChatConversation chat(String id, {String? to, int unread = 0, String status = 'open', DateTime? inbound}) =>
    ChatConversation(channel: ChatChannel.whatsapp, id: id, contactId: '20100000000$id', name: 'Client $id',
        lastMessageAt: DateTime.now(), lastInboundAt: inbound, assignedTo: to, unreadCount: unread, status: status);

class FakeService extends MessagingService {
  FakeService(this.conversation)
      : super(client: SupabaseClient('http://localhost', 'k', authOptions: const AuthClientOptions(autoRefreshToken: false)));
  final ChatConversation conversation;
  final sent = <String>[];
  bool fail = false;

  @override
  String? get myId => 'me';
  @override
  Stream<List<ChatConversation>> streamConversations(ChatChannel channel) => Stream.value([conversation]);
  @override
  Stream<ChatConversation?> streamConversation(ChatChannel channel, String id) => Stream.value(conversation);
  @override
  Stream<List<ChatMessage>> streamMessages(ChatChannel channel, String conversationId, int limit) => Stream.value([
        ChatMessage(id: '3', fromMe: true, content: 'refused', timestamp: DateTime.now(), status: 'failed', errorText: 'why'),
        ChatMessage(id: '2', fromMe: true, content: 'answer', timestamp: DateTime.now(), senderId: 'other', status: 'read'),
        ChatMessage(id: '1', fromMe: false, content: '', timestamp: DateTime(2026), attachments: const [
          ChatAttachment(type: 'file', state: 'ready', path: 'a/b.pdf', name: 'price.pdf', size: 2048),
          ChatAttachment(type: 'image', state: 'pending'),
        ]),
      ]);
  @override
  Future<Map<String, String>> agentNames() async => {'other': 'Omar'};
  @override
  Future<bool> canTakeOver() async => true;
  @override
  Future<void> markRead(ChatConversation c) async {}
  @override
  Future<void> assignIfFree(ChatConversation c) async {}
  @override
  Future<void> sendText(ChatConversation c, String text) async {
    if (fail) throw const MessagingException('server says no');
    sent.add(text);
  }
}

void main() {

  test('rows are read, with or without the new columns', () {
    final old = ChatConversation.fromJson(ChatChannel.whatsapp, {'id': 'a', 'customer_phone': '201000000000'});
    expect((old.unreadCount, old.displayName, old.isClosed), (0, '+201000000000', false));
    final m = ChatMessage.fromJson({'id': 'm', 'from_me': true, 'status': 'read', 'timestamp': '2026-12-01T10:00:00Z',
      'attachments': [{'type': 'image', 'state': 'ready', 'path': 'x'}]});
    expect(m.attachments.single.isReady, isTrue);
    expect(ChatMessage.fromJson({'id': 'm'}).attachments, isEmpty);
  });

  test('24 hour window', () {
    final now = DateTime(2026, 12, 2, 12);
    expect(chat('1', inbound: DateTime(2026, 12, 1, 11)).isReplyWindowClosed(now), isTrue);
    expect(chat('1', inbound: DateTime(2026, 12, 1, 13)).isReplyWindowClosed(now), isFalse);
    expect(chat('1').isReplyWindowClosed(now), isFalse);
  });

  test('inbox filters', () {
    final all = [chat('1'), chat('2', to: 'me', unread: 2), chat('3', to: 'x'), chat('4', status: 'resolved')];
    String ids(InboxFilter f, [String q = '']) => filterConversations(all, f, q, 'me').map((c) => c.id).join();
    expect(ids(InboxFilter.open), '123');
    expect(ids(InboxFilter.mine), '2');
    expect(ids(InboxFilter.unassigned), '1');
    expect(ids(InboxFilter.unread), '2');
    expect(ids(InboxFilter.closed), '4');
    expect(ids(InboxFilter.open, 'client 4'), '4');
  });

  test('gateway answers', () {
    expect(parseGatewayResponse(200, '{"success":true}')['success'], isTrue);
    String error(int s, String b) {
      try {
        parseGatewayResponse(s, b);
      } on MessagingException catch (e) {
        return e.message;
      }
      return 'none';
    }
    expect(error(409, '{"detail":"busy"}'), 'busy');
    expect(error(500, '{"detail":"internal"}'), isNot('internal'));
    expect(error(422, '{"detail":[{"loc":[]}]}'), isNot('none'));
    expect(error(502, '<html>'), isNot('none'));
  });

  test('nothing is sent without a login', () async {
    var calls = 0;
    final s = MessagingService(
        client: SupabaseClient('http://localhost', 'k', authOptions: const AuthClientOptions(autoRefreshToken: false)),
        httpClient: MockClient((_) async {
          calls++;
          return http.Response(jsonEncode({'success': true}), 200);
        }));
    await expectLater(s.sendText(chat('1'), 'x'), throwsA(isA<MessagingException>()));
    expect(calls, 0);
  });

  Future<FakeService> open(WidgetTester t, ChatConversation c, {Size size = const Size(360, 700)}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = FakeService(c);
    await t.pumpWidget(MaterialApp(home: ChatScreen(conversation: c, service: s)));
    await t.pumpAndSettle();
    return s;
  }

  testWidgets('chat shows files, sender and failure reason, and sends', (t) async {
    final s = await open(t, chat('1'));
    for (final text in ['price.pdf', '2 KB', 'Omar', 'why', 'inbox_file_loading']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    await t.enterText(find.byType(TextField), 'hello');
    await t.tap(find.byIcon(Icons.send));
    await t.pumpAndSettle();
    expect(s.sent, ['hello']);
    expect(find.text('hello'), findsNothing);

    s.fail = true;
    await t.enterText(find.byType(TextField), 'keep me');
    await t.tap(find.byIcon(Icons.send));
    await t.pumpAndSettle();
    expect(find.text('server says no'), findsOneWidget);
    expect(find.text('keep me'), findsOneWidget);
  });

  testWidgets('a chat handled by someone else cannot be answered', (t) async {
    await open(t, chat('1', to: 'other'));
    expect(find.byType(TextField), findsNothing);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
  });

  testWidgets('late reply warning', (t) async {
    await open(t, chat('1', inbound: DateTime(2026)));
    expect(find.byIcon(Icons.schedule), findsOneWidget);
  });

  testWidgets('inbox list shows unread count', (t) async {
    final c = chat('1', unread: 3);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ConversationList(
        channel: ChatChannel.whatsapp, service: FakeService(c), chatBuilder: (_) => const SizedBox()))));
    await t.pumpAndSettle();
    expect(find.text('3'), findsOneWidget);
    await t.ensureVisible(find.text('inbox_filter_closed'));
    await t.tap(find.text('inbox_filter_closed'));
    await t.pumpAndSettle();
    expect(find.text('inbox_no_results'), findsOneWidget);
  });
}
