import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/chat_models.dart';
import '../services/messaging_service.dart';

class MessageBubble extends StatelessWidget {
  const MessageBubble({
    super.key,
    required this.message,
    required this.color,
    required this.service,
    this.senderName,
  });

  final ChatMessage message;
  final Color color;
  final MessagingService service;
  final String? senderName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mine = message.fromMe;
    final failed = message.status == 'failed';
    final faded = scheme.onSurface.withValues(alpha: 0.6);

    return Align(
      alignment:
          mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
        constraints: BoxConstraints(
            maxWidth: (MediaQuery.sizeOf(context).width * 0.75).clamp(0, 520)),
        decoration: BoxDecoration(
          color: mine
              ? Color.alphaBlend(color.withValues(alpha: 0.2), scheme.surface)
              : scheme.surface,
          border: failed ? Border.all(color: scheme.error) : null,
          borderRadius: BorderRadiusDirectional.only(
            topStart: const Radius.circular(14),
            topEnd: const Radius.circular(14),
            bottomStart: Radius.circular(mine ? 14 : 2),
            bottomEnd: Radius.circular(mine ? 2 : 14),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (senderName != null && senderName!.isNotEmpty)
              Text(senderName!,
                  style: TextStyle(
                      fontSize: 11, fontWeight: FontWeight.bold, color: color)),
            for (final a in message.attachments)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _Attachment(file: a, service: service),
              ),
            if (message.content.isNotEmpty)
              SelectableText(message.content,
                  style: TextStyle(fontSize: 15, color: scheme.onSurface)),
            if (failed)
              Text(message.errorText ?? 'inbox_status_failed'.tr(),
                  style: TextStyle(fontSize: 12, color: scheme.error)),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(DateFormat('hh:mm a').format(message.timestamp),
                    style: TextStyle(fontSize: 10, color: faded)),
                if (mine && message.status != null) ...[
                  const SizedBox(width: 4),
                  _StatusIcon(message.status!, faded),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusIcon extends StatelessWidget {
  const _StatusIcon(this.status, this.faded);
  final String status;
  final Color faded;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (status) {
      'read' => (Icons.done_all, Colors.blue),
      'delivered' => (Icons.done_all, faded),
      'failed' => (Icons.error_outline, Theme.of(context).colorScheme.error),
      _ => (Icons.done, faded),
    };
    return Tooltip(
      message: 'inbox_status_$status'.tr(),
      child: Icon(icon, size: 14, color: color),
    );
  }
}

class _Attachment extends StatelessWidget {
  const _Attachment({required this.file, required this.service});
  final ChatAttachment file;
  final MessagingService service;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final url = await service.fileUrl(file.path!);
      if (await launchUrl(Uri.parse(url),
          mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (e) {
      debugPrint('Open file failed: $e');
    }
    messenger.showSnackBar(SnackBar(content: Text('inbox_file_error'.tr())));
  }

  @override
  Widget build(BuildContext context) {
    if (file.isReady && file.type == 'image') {
      return GestureDetector(
        onTap: () => _open(context),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: FutureBuilder<String>(
            future: service.fileUrl(file.path!),
            builder: (context, snap) {
              if (snap.hasError) return _tile(context, 'inbox_file_error'.tr());
              return SizedBox(
                width: 260,
                height: 220,
                child: snap.hasData
                    ? Image.network(
                        snap.data!,
                        fit: BoxFit.cover,
                        semanticLabel: file.name ?? 'inbox_file_image'.tr(),
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.broken_image_outlined),
                      )
                    : const Center(child: CircularProgressIndicator()),
              );
            },
          ),
        ),
      );
    }
    if (file.isReady) {
      return InkWell(
        onTap: () => _open(context),
        child: _tile(context, file.name ?? 'inbox_file_${file.type}'.tr()),
      );
    }
    return _tile(
        context,
        file.state == 'pending'
            ? 'inbox_file_loading'.tr()
            : 'inbox_file_missing'.tr());
  }

  Widget _tile(BuildContext context, String label) {
    final icon = switch (file.type) {
      'image' => Icons.image_outlined,
      'video' => Icons.play_circle_outline,
      'audio' => Icons.mic_none,
      _ => Icons.insert_drive_file_outlined,
    };
    final size = file.size;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 28),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
                if (size != null) Text(formatFileSize(size), style: const TextStyle(fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String formatFileSize(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).ceil()} KB'
    : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
