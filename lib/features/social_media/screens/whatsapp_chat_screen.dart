import 'package:flutter/material.dart';

import '../../crm/models/crm_models.dart';
import '../../crm/widgets/convert_dialog.dart';
import '../../messaging/models/chat_models.dart';
import '../../messaging/screens/chat_screen.dart';

class WhatsAppChatScreen extends StatelessWidget {
  const WhatsAppChatScreen({super.key, required this.conversation});
  final ChatConversation conversation;

  @override
  Widget build(BuildContext context) => ChatScreen(
        conversation: conversation,
        extraActions: [
          ConversationCustomerButton(
            source: LeadSource.whatsapp,
            conversationId: conversation.id,
            name: conversation.displayName,
            phone: conversation.contactId,
          ),
        ],
      );
}
