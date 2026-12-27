// The date range picker opened from a page in the record pane, as a client's
// statement does from its filters sheet
// (docs/pane-width-and-overflow.md § A picker sized to the window opens over
// the window, not the pane).

import 'package:admin/app/design_tokens.dart';
import 'package:admin/app/services.dart';
import 'package:admin/app/theme.dart';
import 'package:admin/data/models/value/dashboard_filter.dart';
import 'package:admin/ui/core/list/master_detail_layout.dart';
import 'package:admin/ui/features/dashboard/widgets/filters/date_range_picker_button.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../_localization_helper.dart';

class _FakeServices implements Services {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());
}

class _Statement extends StatefulWidget {
  const _Statement();
  @override
  State<_Statement> createState() => _StatementState();
}

class _StatementState extends State<_Statement> {
  DashboardDateRange range = const DashboardPresetRange(
    DashboardDatePreset.thisMonth,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      actions: [
        IconButton(
          icon: const Icon(Icons.filter_alt_outlined),
          onPressed: () => showModalBottomSheet<void>(
            context: context,
            builder: (_) => StatefulBuilder(
              builder: (context, rebuild) => DateRangePickerButton(
                current: range,
                onChange: (r) => rebuild(() => range = r),
              ),
            ),
          ),
        ),
        ?MasterDetailPaneScope.fullScreenToggleOf(context),
      ],
    ),
  );
}

void main() {
  Future<GoRouter> pump(WidgetTester tester, {double width = 1400}) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      initialLocation: '/clients/a/statement',
      routes: [
        ShellRoute(
          pageBuilder: (context, state, child) => NoTransitionPage<void>(
            key: const ValueKey('master_detail:/clients'),
            child: MasterDetailLayout(
              basePath: '/clients',
              list: const Scaffold(body: Text('LIST')),
              rightPane: child,
              hasPane: state.matchedLocation != '/clients',
              viewMode: state.uri.queryParameters['view'],
            ),
          ),
          routes: [
            GoRoute(
              path: '/clients',
              builder: (_, _) => const SizedBox.shrink(),
            ),
            GoRoute(
              path: '/clients/:id/statement',
              builder: (_, _) => const _Statement(),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      Provider<Services>.value(
        value: _FakeServices(),
        child: MaterialApp.router(
          theme: buildInTheme(InTheme.light),
          localizationsDelegates: kTestLocalizationsDelegates,
          supportedLocales: kTestSupportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  bool isFull(GoRouter router) =>
      router.routerDelegate.currentConfiguration.uri.queryParameters['view'] ==
      'full';

  testWidgets('it opens whole over the window, and a preset is applied', (
    tester,
  ) async {
    await pump(tester);
    final pane = tester.getRect(find.byType(_Statement));
    await tester.tap(find.byIcon(Icons.filter_alt_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('This Month'));
    await tester.pumpAndSettle();

    final picker = tester.getRect(find.byType(DashboardDateRangePopover));
    expect(picker.width, greaterThan(pane.width), reason: 'worth testing');
    expect(picker.left, greaterThanOrEqualTo(0));
    expect(picker.right, lessThanOrEqualTo(1400));

    // Under the pane's clip this one sits outside it and takes no tap.
    final allTime = find.text('All Time');
    expect(tester.getRect(allTime).left, lessThan(pane.left));
    expect(allTime.hitTestable(), findsOneWidget);
    await tester.tap(allTime);
    await tester.pumpAndSettle();
    expect(find.byType(DashboardDateRangePopover), findsNothing);
    expect(find.text('All Time'), findsOneWidget, reason: 'the button says it');
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('a page with a bar of its own has the full-screen button', (
    tester,
  ) async {
    final router = await pump(tester);
    await tester.tap(find.byIcon(Icons.open_in_full));
    await tester.pumpAndSettle();
    expect(isFull(router), isTrue);
    expect(tester.getSize(find.byType(_Statement)).width, 1400);
    await tester.tap(find.byIcon(Icons.close_fullscreen));
    await tester.pumpAndSettle();
    expect(isFull(router), isFalse);
  });

  testWidgets('F does the same', (tester) async {
    final router = await pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(isFull(router), isTrue);
  });

  testWidgets('a phone has no full-screen button', (tester) async {
    await pump(tester, width: 420);
    expect(find.byIcon(Icons.open_in_full), findsNothing);
  });
}
