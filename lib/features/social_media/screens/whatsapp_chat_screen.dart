import 'package:flutter/material.dart';

import '../../messaging/models/chat_models.dart';
import '../../messaging/screens/chat_screen.dart';

class WhatsAppChatScreen extends StatelessWidget {
  const WhatsAppChatScreen({super.key, required this.conversation});
  final ChatConversation conversation;

  @override
  Widget build(BuildContext context) => ChatScreen(
        conversation: conversation,
        extraActions: const [],
      );
}
