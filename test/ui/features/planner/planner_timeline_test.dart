import '../../../_localization_helper.dart';

import 'dart:async';

import 'package:admin/app/design_tokens.dart';
import 'package:admin/ui/features/planner/planner_data.dart';
import 'package:admin/ui/features/planner/planner_timeline.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

PlannerAppointment job(String name, String start, String end) =>
    PlannerAppointment({
      'id': name,
      'client_name': name,
      'description': 'Electrical work',
      'starts_at': start,
      'ends_at': end,
      'confirmation_status': 'confirmed',
      'completed': false,
      'can_edit': true,
    });

Widget timeline({
  required PlannerView view,
  required DateTime start,
  required DateTime end,
  required List<PlannerAppointment> jobs,
  required ValueChanged<PlannerAppointment> open,
  ValueChanged<PlannerInterval>? create,
  tz.Location? zone,
  Future<void> Function(PlannerAppointment, PlannerInterval)? change,
}) => MaterialApp(
  localizationsDelegates: const [SyncLocalizationDelegate()],
  theme: ThemeData(extensions: const [InTheme.light]),
  home: Scaffold(
    body: PlannerTimeline(
      key: ValueKey((view, start)),
      view: view,
      start: start,
      end: end,
      month: start.month,
      zone: zone ?? tz.UTC,
      appointments: jobs,
      onOpen: open,
      onCreate: create,
      onScheduleChanged: change,
    ),
  ),
);

void main() {
  setUpAll(tz_data.initializeTimeZones);

  for (final view in PlannerView.values) {
    testWidgets('all overlapping appointments are reachable in $view', (
      tester,
    ) async {
      final work = [
        for (var i = 0; i < 30; i++)
          job(
            'Job $i',
            '2026-12-28T08:${i.toString().padLeft(2, '0')}:00Z',
            '2026-12-28T10:00:00Z',
          ),
      ];
      final start = DateTime.utc(2026, 12, 28);
      await tester.pumpWidget(
        timeline(
          view: view,
          start: start,
          end: addDays(start, view == PlannerView.daily ? 1 : 7),
          jobs: work,
          open: (_) {},
        ),
      );
      final last = work
          .map((item) => find.byKey(ValueKey(item.id)))
          .reduce(
            (a, b) => tester.getTopLeft(a).dy > tester.getTopLeft(b).dy ? a : b,
          );
      expect(last.hitTestable(), findsNothing);
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('overlapping daily appointments occupy separate rows', (
    tester,
  ) async {
    final first = job('Alpha', '2026-12-28T08:00:00Z', '2026-12-28T10:00:00Z');
    final second = job('Bravo', '2026-12-28T09:00:00Z', '2026-12-28T11:00:00Z');
    await tester.pumpWidget(
      timeline(
        view: PlannerView.daily,
        start: DateTime.utc(2026, 12, 28),
        end: DateTime.utc(2026, 12, 29),
        jobs: [first, second],
        open: (_) {},
      ),
    );
    final alpha = tester.getTopLeft(find.text('Alpha'));
    final bravo = tester.getTopLeft(find.text('Bravo'));
    expect(bravo.dx, greaterThan(alpha.dx));
    expect(bravo.dy, greaterThan(alpha.dy));
  });

  testWidgets(
    'a multi-day job wraps into the next month row and opens the same record',
    (tester) async {
      final work = job('Alpha', '2026-12-27T08:00:00Z', '2026-12-29T11:00:00Z');
      PlannerAppointment? opened;
      await tester.pumpWidget(
        timeline(
          view: PlannerView.monthly,
          start: DateTime.utc(2026, 12, 21),
          end: DateTime.utc(2027, 1, 4),
          jobs: [work],
          open: (item) => opened = item,
        ),
      );
      final bars = find.text('Alpha');
      expect(bars, findsNWidgets(2));
      await tester.tap(bars.last);
      expect(opened?.id, work.id);
    },
  );

  testWidgets('a reverse click selection and a drag snap to quarter hours', (
    tester,
  ) async {
    final selections = <PlannerInterval>[];
    final monday = DateTime.utc(2026, 12, 28);
    await tester.pumpWidget(
      timeline(
        view: PlannerView.daily,
        start: monday,
        end: addDays(monday, 1),
        jobs: [],
        open: (_) {},
        create: selections.add,
      ),
    );
    final header = tester.getCenter(find.text('08:00'));
    final eight = header + const Offset(-33, 40);
    final nineFifteen = eight + const Offset(82.5, 0);
    await tester.tapAt(nineFifteen);
    await tester.pump();
    expect(find.text('Cancel selection'), findsOneWidget);
    await tester.tapAt(eight);
    await tester.pump();
    await tester.dragFrom(
      eight,
      const Offset(82.5, 0),
      kind: PointerDeviceKind.mouse,
    );
    expect(selections, hasLength(2));
    for (final interval in selections) {
      expect(
        interval.start.isAtSameMomentAs(DateTime.utc(2026, 12, 28, 8)),
        isTrue,
      );
      expect(
        interval.end.isAtSameMomentAs(DateTime.utc(2026, 12, 28, 9, 15)),
        isTrue,
      );
    }
  });

  testWidgets(
    'dragging a bar preserves its duration and resize leaves the other edge fixed',
    (tester) async {
      final first = job(
        'Alpha',
        '2026-12-28T08:00:00Z',
        '2026-12-28T10:00:00Z',
      );
      final changes = <PlannerInterval>[];
      await tester.pumpWidget(
        timeline(
          view: PlannerView.daily,
          start: DateTime.utc(2026, 12, 28),
          end: DateTime.utc(2026, 12, 29),
          jobs: [first],
          open: (_) {},
          change: (_, interval) async => changes.add(interval),
        ),
      );
      final bar = tester.getRect(find.byKey(const ValueKey('Alpha')));
      await tester.dragFrom(
        bar.centerLeft + const Offset(44, 0),
        const Offset(66, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(changes, hasLength(1));
      expect(changes.first.start.hour, 9);
      expect(
        changes.first.end.difference(changes.first.start),
        const Duration(hours: 2),
      );
      expect(tester.getRect(find.byKey(const ValueKey('Alpha'))), bar);

      await tester.dragFrom(
        bar.centerRight - const Offset(2, 0),
        const Offset(-33, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(changes, hasLength(2));
      expect(changes.last.start, first.start);
      expect(
        changes.last.end.isAtSameMomentAs(DateTime.utc(2026, 12, 28, 9, 30)),
        isTrue,
      );
    },
  );

  test(
    'calendar edge resizing preserves the clock time across daylight saving',
    () {
      final zone = tz.getLocation('Europe/Bucharest');
      final original = (
        start: tz.TZDateTime(zone, 2026, 3, 26, 8, 15),
        end: tz.TZDateTime(zone, 2026, 3, 28, 16, 45),
      );
      final later = dragPlannerInterval(
        original: original,
        anchor: DateTime.utc(2026, 3, 28),
        target: DateTime.utc(2026, 3, 30),
        kind: PlannerDrag.end,
        zone: zone,
        daily: false,
      );
      expect(later.start, original.start);
      expect(later.end, tz.TZDateTime(zone, 2026, 3, 30, 16, 45));
      final shorter = dragPlannerInterval(
        original: later,
        anchor: DateTime.utc(2026, 3, 26),
        target: DateTime.utc(2026, 3, 27),
        kind: PlannerDrag.start,
        zone: zone,
        daily: false,
      );
      expect(shorter.start, tz.TZDateTime(zone, 2026, 3, 27, 8, 15));
      expect(shorter.end, later.end);
    },
  );

  testWidgets(
    'the December 27 midnight job occupies only its actual dates and hours',
    (tester) async {
      final zone = tz.getLocation('Europe/Bucharest');
      final sunday = DateTime.utc(2026, 12, 27);
      final monday = addDays(sunday, 1);
      final tuesday = addDays(monday, 1);
      final work = job(
        'Electrical installation',
        '2026-12-27T00:00:00+02:00',
        '2026-12-28T01:00:00+02:00',
      );
      final bar = find.byKey(ValueKey(work.id));

      await tester.pumpWidget(
        timeline(
          view: PlannerView.daily,
          start: monday,
          end: tuesday,
          zone: zone,
          jobs: [work],
          open: (_) {},
        ),
      );
      expect(find.text('00:00').hitTestable(), findsOneWidget);
      expect(tester.getRect(bar).left, closeTo(1, 0.1));
      expect(tester.getSize(bar).width, closeTo(64, 0.1));

      await tester.pumpWidget(
        timeline(
          view: PlannerView.daily,
          start: tuesday,
          end: addDays(tuesday, 1),
          zone: zone,
          jobs: [work],
          open: (_) {},
        ),
      );
      expect(bar, findsNothing);

      await tester.pumpWidget(
        timeline(
          view: PlannerView.weekly,
          start: monday,
          end: addDays(monday, 7),
          zone: zone,
          jobs: [work],
          open: (_) {},
        ),
      );
      expect(tester.getCenter(bar).dx, closeTo(800 / 14, 0.1));
      expect(tester.getSize(bar).width, closeTo(800 / 7 - 2, 0.1));

      await tester.pumpWidget(
        timeline(
          view: PlannerView.monthly,
          start: addDays(monday, -7),
          end: addDays(monday, 7),
          zone: zone,
          jobs: [work],
          open: (_) {},
        ),
      );
      expect(find.text('Monday'), findsOneWidget);
      expect(bar, findsNWidgets(2));
      expect(tester.getSize(bar.first).width, closeTo(800 / 7 - 2, 0.1));
      expect(tester.getSize(bar.last).width, closeTo(800 / 7 - 2, 0.1));
      expect(tester.getCenter(bar.first).dx, closeTo(800 * 6.5 / 7, 0.1));
      expect(tester.getCenter(bar.last).dx, closeTo(800 / 14, 0.1));
    },
  );

  testWidgets('a failed save clears the preview and retains the original bar', (
    tester,
  ) async {
    final work = job('Alpha', '2026-12-28T08:00:00Z', '2026-12-28T10:00:00Z');
    final response = Completer<void>();
    await tester.pumpWidget(
      timeline(
        view: PlannerView.daily,
        start: DateTime.utc(2026, 12, 28),
        end: DateTime.utc(2026, 12, 29),
        jobs: [work],
        open: (_) {},
        change: (_, _) async {
          try {
            await response.future;
          } on StateError {
            // The screen reports the failed API request and leaves its data intact.
          }
        },
      ),
    );
    final bar = find.byKey(ValueKey(work.id));
    final oldPosition = tester.getRect(bar);
    await tester.dragFrom(
      oldPosition.centerLeft + const Offset(45, 0),
      const Offset(66, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(find.text('09:00–11:00'), findsOneWidget);
    response.completeError(StateError('Save failed'));
    await tester.pumpAndSettle();
    expect(find.text('09:00–11:00'), findsNothing);
    expect(tester.getRect(bar), oldPosition);
  });

  test('company midnight follows daylight saving changes', () {
    final zone = tz.getLocation('Europe/Bucharest');
    final start = zonedMidnight(zone, DateTime.utc(2026, 3, 29));
    final end = zonedMidnight(zone, DateTime.utc(2026, 3, 30));
    expect(end.difference(start).inHours, 23);
  });
}
