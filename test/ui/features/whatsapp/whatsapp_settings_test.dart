import 'dart:convert';

import 'package:admin/app/design_tokens.dart';
import 'package:admin/app/theme.dart';
import 'package:admin/data/services/api_client.dart';
import 'package:admin/data/services/api_credentials.dart';
import 'package:admin/data/services/password_cache.dart';
import 'package:admin/data/services/whatsapp/whatsapp_api.dart';
import 'package:admin/ui/features/whatsapp/whatsapp_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import '../../../_localization_helper.dart';

void main() {
  testWidgets('saving settings leaves a stored access token write-only', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final saves = <Map<String, dynamic>>[];
    final config = {
      'app_id': '101',
      'waba_id': '102',
      'phone_number_id': '103',
      'has_access_token': true,
      'enabled': true,
    };
    final client = ApiClient(
      credentials: ValueNotifier(
        const ApiCredentials(baseUrl: 'https://test', token: 'local-api-token'),
      ),
      passwordCache: PasswordCache(),
      onUnauthorized: () async {},
      httpClient: MockClient((request) async {
        if (request.method == 'PUT') {
          saves.add(jsonDecode(request.body) as Map<String, dynamic>);
        }
        final data = request.url.path.endsWith('/catalog') ? [] : config;
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [SyncLocalizationDelegate()],
        theme: buildInTheme(InTheme.light),
        home: Scaffold(
          body: WhatsAppSettings(api: WhatsAppApi(client, () => true)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final field = tester.widget<TextFormField>(find.byType(TextFormField).last);
    expect(field.controller?.text, isEmpty);
    expect(
      tester
          .widgetList<EditableText>(find.byType(EditableText))
          .last
          .obscureText,
      isTrue,
    );
    final save = find.widgetWithText(FilledButton, 'Save');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saves.single.containsKey('whatsapp_access_token'), isFalse);

    final remove = find.widgetWithText(
      CheckboxListTile,
      'Remove the saved token',
    );
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saves.last.containsKey('whatsapp_access_token'), isTrue);
    expect(saves.last['whatsapp_access_token'], isNull);
    expect(saves.last['enabled'], isFalse);
  });
}
