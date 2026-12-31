import 'package:admin/l10n/localization.dart';
import 'package:material_ui/material_ui.dart';

class WhatsAppMessageTile extends StatefulWidget {
  const WhatsAppMessageTile({
    super.key,
    required this.message,
    this.onDownload,
    this.customerName,
  });

  final Map<String, dynamic> message;
  final String? customerName;
  final Future<void> Function(String name)? onDownload;

  @override
  State<WhatsAppMessageTile> createState() => _WhatsAppMessageTileState();
}

class _WhatsAppMessageTileState extends State<WhatsAppMessageTile> {
  bool _downloading = false;

  Future<void> _download(String name) async {
    setState(() => _downloading = true);
    try {
      await widget.onDownload!(name);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('whatsapp_attachment_error'))),
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final attachment = message['attachment'] as Map<String, dynamic>?;
    final name = attachment?['name'] as String?;
    final theme = Theme.of(context);
    final outgoing = message['direction'] == 'outbound';
    final status = message['state'] as String?;
    final rawTime = message['received_at'] as String? ?? '';
    final time = DateTime.tryParse(rawTime)?.toLocal();
    final dates = MaterialLocalizations.of(context);
    final replyTo = message['reply_to'] as Map<String, dynamic>?;
    final title =
        message['body'] as String? ??
        message['template'] as String? ??
        context.tr(
          message['type'] == 'bot_reply'
              ? 'whatsapp_bot_reply'
              : 'whatsapp_message_type',
        );
    return Align(
      alignment: outgoing
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Card(
          color: outgoing
              ? theme.colorScheme.secondaryContainer
              : theme.colorScheme.surfaceContainerLow,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Text(
                  outgoing
                      ? context.tr('whatsapp_from_bot')
                      : widget.customerName ??
                            context.tr('whatsapp_from_customer'),
                  style: theme.textTheme.labelMedium,
                ),
                if (replyTo != null)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: BorderDirectional(
                        start: BorderSide(
                          color: theme.colorScheme.outlineVariant,
                          width: 3,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('whatsapp_replying_to'),
                            style: theme.textTheme.labelMedium,
                          ),
                          Text(
                            (replyTo['body'] as String?) ??
                                context.tr('whatsapp_message_type'),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (name == null || message['body'] != null)
                  SelectableText(title),
                if (name != null && widget.onDownload != null)
                  Tooltip(
                    message: context.tr('whatsapp_download_attachment'),
                    child: OutlinedButton.icon(
                      onPressed: _downloading ? null : () => _download(name),
                      icon: _downloading
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_outlined),
                      label: Text(name),
                    ),
                  ),
                if (time != null || status != null)
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: [
                      if (time != null)
                        Text(
                          '${dates.formatMediumDate(time)} · ${dates.formatTimeOfDay(TimeOfDay.fromDateTime(time))}',
                          style: theme.textTheme.bodySmall,
                        ),
                      if (status != null)
                        Text(
                          context.tr('whatsapp_state_$status'),
                          style: theme.textTheme.labelSmall,
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
