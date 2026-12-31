import 'package:admin/l10n/localization.dart';
import 'package:material_ui/material_ui.dart';

class WhatsAppMessageTile extends StatelessWidget {
  const WhatsAppMessageTile({super.key, required this.message});

  final Map<String, dynamic> message;

  @override
  Widget build(BuildContext context) {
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
                  context.tr(
                    outgoing ? 'whatsapp_from_bot' : 'whatsapp_from_customer',
                  ),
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
                SelectableText(title),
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
