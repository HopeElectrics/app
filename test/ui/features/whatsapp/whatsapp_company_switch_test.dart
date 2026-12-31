import 'dart:async';
import 'dart:convert';

import 'package:admin/app/design_tokens.dart';
import 'package:admin/app/services.dart';
import 'package:admin/app/theme.dart';
import 'package:admin/data/repositories/auth_repository.dart';
import 'package:admin/data/services/api_client.dart';
import 'package:admin/data/services/api_credentials.dart';
import 'package:admin/data/services/password_cache.dart';
import 'package:admin/ui/features/whatsapp/whatsapp_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../_localization_helper.dart';

class _Auth extends Fake implements AuthRepository {
  @override
  final ValueNotifier<AuthSession?> session = ValueNotifier<AuthSession?>(
    const AuthSession(
      baseUrl: 'https://test',
      isHosted: false,
      accountId: 'account',
      currentCompanyId: 'north',
      companies: [
        AuthCompany(
          id: 'north',
          name: 'North',
          displayName: 'North',
          permissions: '',
          isAdmin: true,
          isOwner: true,
        ),
        AuthCompany(
          id: 'south',
          name: 'South',
          displayName: 'South',
          permissions: '',
          isAdmin: true,
          isOwner: true,
        ),
      ],
    ),
  );

  @override
  final ValueNotifier<ApiCredentials?> credentials =
      ValueNotifier<ApiCredentials?>(null);

  void select(String companyId) {
    // Match AuthRepository's session and credential update order.
    session.value = session.value!.copyWith(currentCompanyId: companyId);
    credentials.value = ApiCredentials(
      baseUrl: 'https://test',
      token: '$companyId-token',
      companyId: companyId,
    );
  }
}

class _Services extends Fake implements Services {
  _Services(this.auth, this.apiClient);

  @override
  final _Auth auth;
  @override
  final ApiClient apiClient;
}

void main() {
  testWidgets('WhatsApp reloads the inbox and settings on company switch', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1000, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final auth = _Auth()..select('north');
    final delayedThread = Completer<void>();
    final reads = <String>[];
    final client = ApiClient(
      credentials: auth.credentials,
      passwordCache: PasswordCache(),
      onUnauthorized: () async {},
      httpClient: MockClient((request) async {
        final token = request.headers['X-API-TOKEN'];
        expect(token, anyOf('north-token', 'south-token'));
        final north = token == 'north-token';
        final team = north ? 'North' : 'South';
        final path = request.url.path;
        if (path.endsWith('/inbox/conversation')) {
          if (north) await delayedThread.future;
        }
        if (path.endsWith('/read')) reads.add(token!);
        final Object data = switch (path) {
          '/api/v1/whatsapp/inbox' => [
            {
              'client_id': 'client',
              'contact_id': 'contact',
              'client_name': '$team Company',
              'contact_name': 'Billing contact',
              'whatsapp_name': '$team Contact',
              'phone': north ? '+12025550123' : '+12025550124',
              'unread_count': north ? 4 : 2,
            },
          ],
          '/api/v1/whatsapp/clients/client/contacts/contact/inbox/conversation' =>
            [
              {
                'id': 42,
                'direction': 'outbound',
                'body': '$team reply',
                'state': 'delivered',
              },
              {'id': 42, 'direction': 'inbound', 'body': '$team message'},
            ],
          '/api/v1/whatsapp/clients/client/contacts/contact/inbox/read' => {
            'read': true,
          },
          '/api/v1/whatsapp/connection' => {
            'app_id': north ? '101' : '201',
            'waba_id': north ? '102' : '202',
            'phone_number_id': north ? '103' : '203',
            'has_access_token': north,
            'enabled': north,
          },
          '/api/v1/whatsapp/catalog' => [
            {'name': '${team}_template', 'language': 'en_US'},
          ],
          _ => fail('Unexpected WhatsApp request: $path'),
        };
        return http.Response(
          jsonEncode({
            'data': data,
            if (path == '/api/v1/whatsapp/inbox')
              'unassigned_count': north ? 1 : 0,
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    await tester.pumpWidget(
      Provider<Services>.value(
        value: _Services(auth, client),
        child: MaterialApp(
          theme: buildInTheme(InTheme.light),
          localizationsDelegates: const [SyncLocalizationDelegate()],
          home: const WhatsAppScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('North Contact'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('Unassigned (1)'), findsOneWidget);
    await tester.tap(find.text('North Contact'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    auth.select('south');
    await tester.pumpAndSettle();
    delayedThread.complete();
    await tester.pumpAndSettle();
    expect(find.text('South Contact'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Unassigned (1)'), findsNothing);
    expect(find.text('+12025550124'), findsOneWidget);
    expect(find.text('North Contact'), findsNothing);
    expect(find.text('North message'), findsNothing);
    expect(reads, isEmpty);

    await tester.tap(find.text('South Contact'));
    await tester.pumpAndSettle();
    expect(find.text('South message'), findsOneWidget);
    expect(find.text('Delivered'), findsOneWidget);
    expect(find.text('South Contact'), findsNWidgets(2));
    expect(
      tester.getCenter(find.text('South message')).dy,
      lessThan(tester.getCenter(find.text('South reply')).dy),
    );
    expect(reads, ['south-token']);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(Tab, 'Settings'));
    await tester.pumpAndSettle();
    expect(find.text('203'), findsOneWidget);
    expect(find.text('South_template'), findsOneWidget);
    expect(find.text('Remove the saved token'), findsNothing);
    await tester.enterText(
      find.byType(TextFormField).last,
      'unsaved-south-token',
    );

    auth.select('north');
    await tester.pumpAndSettle();
    expect(find.text('North Contact'), findsOneWidget);
    await tester.tap(find.widgetWithText(Tab, 'Settings'));
    await tester.pumpAndSettle();
    expect(find.text('103'), findsOneWidget);
    expect(find.text('North_template'), findsOneWidget);
    expect(find.text('South_template'), findsNothing);
    final tokenField = tester.widget<TextFormField>(
      find.byType(TextFormField).last,
    );
    expect(tokenField.controller!.text, '••••••••');
  });
}
