import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/auth_provider.dart';
import '../data/ai_assistant_repository.dart';
import '../models/ai_models.dart';

final aiAssistantRepoProvider = Provider<AiAssistantRepository>(
  (ref) => AiAssistantRepository(),
);

final currentConversationIdProvider = StateProvider<String?>((ref) {
  ref.watch(currentUserIdProvider);
  return null;
});

final conversationsProvider = StreamProvider<List<AiConversation>>((ref) {
  ref.watch(currentUserIdProvider);
  final repo = ref.watch(aiAssistantRepoProvider);
  return repo.watchConversations();
});

final messagesProvider =
    StreamProvider.family<List<AiMessage>, String>((ref, conversationId) {
  final repo = ref.watch(aiAssistantRepoProvider);
  return repo.watchMessages(conversationId);
});
