import 'package:flutter/material.dart';

import '../../messaging/models/chat_models.dart';
import '../../messaging/screens/conversation_list.dart';
import 'whatsapp_chat_screen.dart';

class WhatsAppInboxScreen extends StatelessWidget {
  const WhatsAppInboxScreen({super.key});

  @override
  Widget build(BuildContext context) => ConversationList(
        channel: ChatChannel.whatsapp,
        chatBuilder: (c) => WhatsAppChatScreen(conversation: c),
      );
}
