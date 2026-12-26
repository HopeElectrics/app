import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:admin/data/models/api/project_api_model.dart';
import 'package:admin/data/models/api/task_api_model.dart';
import 'package:admin/data/models/api/task_status_api_model.dart';
import 'package:admin/ui/features/tasks/widgets/finished_project_offer.dart';

import '../shell/_shell_test_helpers.dart';

/// Finishing a project's last open task offers to archive the project
/// (invoiceninja/app#264) — only when the server's list proves it was the
/// last.
void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  TaskApi task(String id, String status) =>
      TaskApi(id: id, statusId: status, projectId: 'p1', updatedAt: 1);

  /// The toasts after t1, now in [status], was finished. [local] is what the
  /// device holds beside it, [server] what the server lists; null is offline.
  Future<ShellFixture> finish(
    WidgetTester tester, {
    String status = 'done',
    List<TaskApi> local = const [],
    List<TaskApi>? server = const [],
  }) async {
    // The database is opened in real time, as every write to it below is: one
    // opened in the test's fake time never answers a real-time write.
    final fixture = (await tester.runAsync(
      () => buildFixture(
        companies: [const FakeCompany(id: 'co1', name: 'Co')],
        closeStreamsSynchronously: true,
        httpClient: MockClient((request) async {
          if (server == null || !request.url.path.endsWith('/tasks')) {
            throw http.ClientException('offline');
          }
          return http.Response(
            jsonEncode({
              'data': [
                for (final t in [task('t1', status), ...server]) t.toJson(),
              ],
            }),
            200,
            headers: {
              'content-type': 'application/json',
              'x-app-version': '5.13.0',
              'x-minimum-client-version': '5.0.0',
            },
          );
        }),
      ),
    ))!;
    addTearDown(fixture.dispose);
    final services = fixture.services;
    await tester.runAsync(() async {
      await services.taskStatuses.applyBundle(
        companyId: 'co1',
        bundle: const [
          TaskStatusApi(id: 'open', name: 'Ready', statusOrder: 1),
          TaskStatusApi(id: 'done', name: 'Done', statusOrder: 2),
        ],
      );
      await services.projects.applyUpdateResponse(
        companyId: 'co1',
        serverResponse: const ProjectApi(id: 'p1', name: 'Website'),
      );
      for (final t in [task('t1', status), ...local]) {
        await services.tasks.applyUpdateResponse(
          companyId: 'co1',
          serverResponse: t,
        );
      }
    });
    final before = (await tester.runAsync(
      () => services.tasks.getByIds(companyId: 'co1', ids: ['t1']),
    ))!.single;
    await tester.pumpWidget(
      wrapWithShell(
        services,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => offerToArchiveFinishedProject(
                context,
                companyId: 'co1',
                task: before,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await settle(tester);
    return fixture;
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 1));
  }

  testWidgets('the last open task offers it, and the button archives', (
    tester,
  ) async {
    final f = await finish(tester, local: [task('t2', 'done')]);
    final toast = f.services.toasts.toasts.single;
    expect(toast.message, 'No open tasks left in Website');
    expect(toast.action!.label, 'Archive Project');

    toast.action!.onPressed();
    await settle(tester);
    final project = await tester.runAsync(
      () => f.services.projects.watch(companyId: 'co1', id: 'p1').first,
    );
    expect(project!.archivedAt, isNotNull);
    await done(tester);
  });

  testWidgets('another open task on the device: nothing', (tester) async {
    final f = await finish(tester, local: [task('t2', 'open')]);
    expect(f.services.toasts.toasts, isEmpty);
    await done(tester);
  });

  testWidgets('one only the server knows of counts too', (tester) async {
    final f = await finish(tester, server: [task('t9', 'open')]);
    expect(f.services.toasts.toasts, isEmpty);
    await done(tester);
  });

  testWidgets('offline it cannot be proven: nothing', (tester) async {
    final f = await finish(tester, server: null);
    expect(f.services.toasts.toasts, isEmpty);
    await done(tester);
  });

  testWidgets('a move that finishes nothing asks nothing', (tester) async {
    final f = await finish(tester, status: 'open');
    expect(f.services.toasts.toasts, isEmpty);
    await done(tester);
  });
}
