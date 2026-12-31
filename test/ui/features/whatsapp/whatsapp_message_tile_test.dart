import 'package:admin/ui/features/whatsapp/whatsapp_message_tile.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../_localization_helper.dart';

void main() {
  testWidgets('a bot reply shows the customer message and delivery state', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [SyncLocalizationDelegate()],
        home: const Scaffold(
          body: WhatsAppMessageTile(
            message: {
              'direction': 'outbound',
              'type': 'bot_reply',
              'body': 'Your appointment has been confirmed.',
              'reply_to': {'body': 'Confirm'},
              'state': 'delivered',
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Replying to'), findsOneWidget);
    expect(find.text('Confirm'), findsOneWidget);
    expect(find.text('Your appointment has been confirmed.'), findsOneWidget);
    expect(find.text('Delivered'), findsOneWidget);
  });

  testWidgets('a contact attachment keeps its caption and downloads by name', (
    tester,
  ) async {
    String? downloaded;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [SyncLocalizationDelegate()],
        home: Scaffold(
          body: WhatsAppMessageTile(
            message: const {
              'direction': 'inbound',
              'body': 'Test receipt',
              'attachment': {'name': 'receipt.pdf'},
            },
            onDownload: (name) async => downloaded = name,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Test receipt'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'receipt.pdf'));
    await tester.pumpAndSettle();
    expect(downloaded, 'receipt.pdf');
  });
}
