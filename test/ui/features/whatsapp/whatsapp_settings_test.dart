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
  testWidgets('the saved token mask retains, replaces, and removes the token', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final saves = <Map<String, dynamic>>[];
    final config = <String, Object?>{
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
          final changes = jsonDecode(request.body) as Map<String, dynamic>;
          saves.add(changes);
          if (changes.containsKey('whatsapp_access_token')) {
            config['has_access_token'] =
                changes['whatsapp_access_token'] != null;
          }
          config['enabled'] = changes['enabled'] == true;
        }
        final data = request.url.path.endsWith('/catalog')
            ? <Object>[]
            : config;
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
    expect(field.controller?.text, '••••••••');
    expect(
      tester
          .widgetList<EditableText>(find.byType(EditableText))
          .last
          .obscureText,
      isTrue,
    );
    final save = find.widgetWithText(FilledButton, 'Save');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    final option = find.byType(SwitchListTile).last;
    await tester.ensureVisible(option);
    await tester.tap(option);
    await tester.pumpAndSettle();
    await tester.ensureVisible(save);
    expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saves.single.containsKey('whatsapp_access_token'), isFalse);

    final token = find.byType(TextFormField).last;
    await tester.ensureVisible(token);
    await tester.enterText(token, 'new-test-credential');
    await tester.pumpAndSettle();
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saves.last['whatsapp_access_token'], 'new-test-credential');
    expect(tester.widget<TextFormField>(token).controller?.text, '••••••••');

    await tester.ensureVisible(token);
    await tester.enterText(token, '');
    await tester.pumpAndSettle();
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saves.last.containsKey('whatsapp_access_token'), isTrue);
    expect(saves.last['whatsapp_access_token'], isNull);
    expect(saves.last['enabled'], isFalse);
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
  });
}
