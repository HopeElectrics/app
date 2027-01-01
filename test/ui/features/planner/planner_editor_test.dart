import 'package:admin/app/theme.dart';

import '../../../_localization_helper.dart';

import 'dart:convert';

import 'package:admin/app/design_tokens.dart';
import 'package:admin/app/services.dart';
import 'package:admin/data/models/api/client_api_model.dart';
import 'package:admin/data/models/domain/client.dart';
import 'package:admin/data/models/domain/company.dart';
import 'package:admin/data/repositories/auth_repository.dart';
import 'package:admin/data/repositories/client_repository.dart';
import 'package:admin/data/repositories/company_repository.dart';
import 'package:admin/data/services/api_client.dart';
import 'package:admin/data/services/api_credentials.dart';
import 'package:admin/data/services/password_cache.dart';
import 'package:admin/domain/entity_state.dart';
import 'package:admin/ui/features/planner/planner_data.dart';
import 'package:admin/ui/features/planner/planner_editor.dart';
import 'package:admin/ui/features/planner/planner_screen.dart';
import 'package:admin/utils/formatting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

class _Auth extends Fake implements AuthRepository {
  @override
  final credentials = ValueNotifier<ApiCredentials?>(
    const ApiCredentials(
      baseUrl: 'https://test',
      token: 'token',
      companyId: 'company',
    ),
  );

  @override
  final session = ValueNotifier<AuthSession?>(
    const AuthSession(
      baseUrl: 'https://test',
      isHosted: false,
      accountId: 'account',
      companies: [],
      currentCompanyId: 'company',
    ),
  );
}

class _Clients extends Fake implements ClientRepository {
  final client = Client.fromApi(const ClientApi(id: 'client', name: 'Roxy'));

  @override
  Stream<Client?> watch({required String companyId, required String id}) =>
      Stream.value(client);

  @override
  Stream<List<Client>> watchPage({
    required String companyId,
    int loadedPages = 1,
    String? search,
    Set<EntityState> states = const {EntityState.active},
    String sortField = 'name',
    bool sortAscending = true,
    Map<int, Set<String>> customFilters = const {},
    Map<String, Set<String>> extraFilters = const {},
    String? badgeModeId,
  }) => Stream.value([client]);
  @override
  Future<bool> ensurePageLoaded({
    required String companyId,
    required int page,
    String? search,
    Set<EntityState> states = const {EntityState.active},
    Map<String, Set<String>> extraFilters = const {},
    bool ignoreCursor = false,
  }) async => true;
}

class _Company extends Fake implements CompanyRepository {
  @override
  Stream<Company?> watchCompany(String companyId) => Stream.value(null);
}

class _Services extends Fake implements Services {
  _Services({ApiClient? apiClient}) : _apiClient = apiClient;

  final ApiClient? _apiClient;

  @override
  ApiClient get apiClient => _apiClient!;

  @override
  final CompanyRepository company = _Company();

  @override
  final AuthRepository auth = _Auth();
  @override
  final ClientRepository clients = _Clients();
  @override
  Formatter? formatterIfReady(String companyId) => null;
}

void main() {
  setUpAll(tz_data.initializeTimeZones);

  test('Planner rejects stale company actions and responses', () async {
    var active = true;
    var requests = 0;
    final api = PlannerApi(
      ApiClient(
        credentials: ValueNotifier(
          const ApiCredentials(baseUrl: 'https://test', token: 'token'),
        ),
        passwordCache: PasswordCache(),
        onUnauthorized: () async {},
        httpClient: MockClient((_) async {
          requests++;
          active = false;
          return http.Response(
            '{"data": {}}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      ),
      () => active,
    );

    await expectLater(api.options(), throwsStateError);
    await expectLater(api.unlock(), throwsStateError);
    expect(requests, 1);
  });

  testWidgets('calendar starts read-only and publishes through the summary', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var editing = false;
    final calendarActions = <String>[];
    final client = ApiClient(
      credentials: ValueNotifier(
        const ApiCredentials(baseUrl: 'https://test', token: 'token'),
      ),
      passwordCache: PasswordCache(),
      onUnauthorized: () async {},
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (request.method == 'POST') {
          calendarActions.add(path.split('/').last);
          if (path.endsWith('/publish')) {
            expect(jsonDecode(request.body), {
              'preview': 'staged-preview',
              'keep_published_responses': true,
            });
          }
          editing = path.endsWith('/unlock');
        }
        final Object data = switch (path.split('/').last) {
          'options' => {
            'timezone': 'Europe/Bucharest',
            'can_create': true,
            'current_user_id': 'worker',
            'users': <Object>[],
          },
          'appointments' => <Object>[],
          _ => {
            'editing': editing,
            'can_unlock': !editing,
            'can_recover': editing,
            'editing_owner': editing ? 'Test editor' : null,
            'changes': editing
                ? {'created': 1, 'confirmation_conflicts': 1}
                : null,
            'publish_preview': editing ? 'staged-preview' : null,
            'recovery_session': editing ? 'staged-session' : null,
          },
        };
        return http.Response(
          jsonEncode({'data': data}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    await tester.pumpWidget(
      Provider<Services>.value(
        value: _Services(apiClient: client),
        child: MaterialApp(
          localizationsDelegates: const [SyncLocalizationDelegate()],
          theme: buildInTheme(InTheme.light),
          home: const PlannerScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('New appointment'), findsNothing);
    await tester.tap(find.byTooltip('Unlock calendar'));
    await tester.pumpAndSettle();
    expect(find.text('New appointment'), findsOneWidget);
    expect(find.text('Editing: Test editor'), findsOneWidget);
    await tester.tap(find.byTooltip('Publish and lock calendar'));
    await tester.pumpAndSettle();
    expect(find.text('Created: 1'), findsOneWidget);
    expect(find.text('Conflicting confirmation changes: 1'), findsOneWidget);
    await tester.tap(find.text('Keep responses and publish'));
    await tester.pumpAndSettle();
    expect(find.text('New appointment'), findsNothing);
    expect(calendarActions, ['unlock', 'publish']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final dark in [false, true]) {
    testWidgets('create, edit and reload a Planner appointment (dark: $dark)', (
      tester,
    ) async {
      final zone = tz.getLocation('Europe/Bucharest');
      final start = tz.TZDateTime(zone, 2026, 12, 27);
      final end = tz.TZDateTime(zone, 2026, 12, 28, 1);
      final records = <Map<String, dynamic>>[];
      final writes = <http.Request>[];
      final api = PlannerApi(
        ApiClient(
          credentials: ValueNotifier(
            const ApiCredentials(baseUrl: 'https://test', token: 'token'),
          ),
          passwordCache: PasswordCache(),
          onUnauthorized: () async {},
          httpClient: MockClient((request) async {
            Object data;
            if (request.url.path.endsWith('/options')) {
              data = const <String, List<Object>>{
                'client_contact_id': [
                  {'id': 'contact-one', 'label': 'Maria Popescu'},
                  {'id': 'contact-two', 'label': 'Ioana Popescu'},
                ],
                'project_id': [],
                'quote_id': [],
                'task_id': [],
              };
            } else if (request.method == 'GET') {
              data = records;
            } else {
              writes.add(request);
              final input = jsonDecode(request.body) as Map<String, dynamic>;
              if (request.method == 'POST') {
                records.add({
                  ...input,
                  'client_name': 'Roxy',
                  'can_edit': true,
                });
              } else {
                records.single.addAll(input);
              }
              data = records.single;
            }
            return http.Response(
              jsonEncode({'data': data}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }),
        ),
        () => true,
      );
      PlannerAppointment? item;
      await tester.pumpWidget(
        Provider<Services>.value(
          value: _Services(),
          child: MaterialApp(
            localizationsDelegates: const [SyncLocalizationDelegate()],
            theme: buildInTheme(dark ? InTheme.dark : InTheme.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<bool>(
                    context: context,
                    builder: (_) => PlannerEditor(
                      companyId: 'company',
                      api: api,
                      users: const [(id: 'worker', label: 'Worker')],
                      currentUserId: 'worker',
                      zone: zone,
                      initialStart: start,
                      initialEnd: end,
                      appointment: item,
                    ),
                  ),
                  child: const Text('Open editor'),
                ),
              ),
            ),
          ),
        ),
      );
      Finder field(String label) => find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == label,
      );

      Future<void> open() async {
        await tester.tap(find.text('Open editor'));
        await tester.pumpAndSettle();
        expect(find.text('Save appointment').hitTestable(), findsOneWidget);
        expect(find.text('Europe/Bucharest'), findsNothing);
        expect(find.text('Duration: 25:00'), findsOneWidget);
        expect(field('Address'), findsNothing);
        expect(
          tester.getTopLeft(field('Client')).dy,
          lessThan(tester.getTopLeft(field('Work description')).dy),
        );
        expect(
          tester.getTopLeft(field('Start date')).dy,
          lessThan(tester.getTopLeft(field('End date')).dy),
        );
      }

      await open();
      final save = find.text('Save appointment');
      final cancel = find.text('Cancel');
      expect(
        tester.getCenter(save).dy,
        closeTo(tester.getCenter(cancel).dy, 1),
      );
      expect(
        tester.getCenter(save).dx,
        greaterThan(tester.getCenter(cancel).dx),
      );
      await tester.enterText(field('Client'), 'Rox');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Roxy').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(field('Contact'));
      await tester.enterText(field('Contact'), 'Maria');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Maria Popescu').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        field('Work description'),
        'Electrical installation',
      );
      await tester.tap(find.text('Save appointment'));
      await tester.pumpAndSettle();
      expect(writes.single.method, 'POST');
      expect(records.single['client_contact_id'], 'contact-one');
      expect(find.byType(PlannerEditor), findsNothing);
      expect(records.single['starts_at'], start.toUtc().toIso8601String());

      records.single['project_id'] = 'historical-project';
      item = (await api.appointments(start, end)).single;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(380, 470);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpAndSettle();
      await open();
      final saveY = tester.getCenter(find.text('Save appointment')).dy;
      await tester.ensureVisible(field('End time'));
      await tester.pumpAndSettle();
      expect(field('End time').hitTestable(), findsOneWidget);
      expect(tester.getCenter(find.text('Save appointment')).dy, saveY);
      await tester.ensureVisible(field('End date'));
      await tester.enterText(field('End date'), '2026-12-26');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save appointment'));
      await tester.pumpAndSettle();
      expect(find.text('The end must be after the start.'), findsOneWidget);
      expect(writes, hasLength(1));
      await tester.ensureVisible(field('End date'));
      await tester.enterText(field('End date'), '2026-12-28');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.ensureVisible(field('Work description'));
      await tester.enterText(
        field('Work description'),
        'Electrical inspection',
      );
      await tester.tap(find.text('Save appointment'));
      await tester.pumpAndSettle();
      expect(writes.last.method, 'PUT');
      final edit = jsonDecode(writes.last.body) as Map<String, dynamic>;
      expect(edit.containsKey('project_id'), isFalse);
      expect(records.single['project_id'], 'historical-project');
      expect(find.byType(PlannerEditor), findsNothing);
      final refreshed = (await api.appointments(start, end)).single;
      expect(refreshed.description, 'Electrical inspection');
      expect(refreshed.start.isAtSameMomentAs(start), isTrue);
      expect(refreshed.end.isAtSameMomentAs(end), isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
