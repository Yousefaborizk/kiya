import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../providers/auth_provider.dart';
import '../models/notification_model.dart';
import '../services/notification_service.dart';

final notificationServiceProvider =
    Provider<NotificationService>((_) => NotificationService());

final notificationsStreamProvider =
    StreamProvider<List<AppNotification>>((ref) {
  ref.watch(currentUserIdProvider);
  return ref.watch(notificationServiceProvider).streamNotifications();
});

final unreadCountProvider = StreamProvider<int>((ref) {
  ref.watch(currentUserIdProvider);
  return ref.watch(notificationServiceProvider).streamUnreadCount();
});
