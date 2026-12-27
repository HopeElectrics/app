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
  Future<void> Function(PlannerAppointment, PlannerInterval)? change,
}) => MaterialApp(
  theme: ThemeData(extensions: const [InTheme.light]),
  home: Scaffold(
    body: PlannerTimeline(
      view: view,
      start: start,
      end: end,
      month: start.month,
      zone: tz.UTC,
      appointments: jobs,
      onOpen: open,
      onCreate: create,
      onScheduleChanged: change,
    ),
  ),
);

void main() {
  setUpAll(tz_data.initializeTimeZones);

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

  test('company midnight follows daylight saving changes', () {
    final zone = tz.getLocation('Europe/Bucharest');
    final start = zonedMidnight(zone, DateTime.utc(2026, 3, 29));
    final end = zonedMidnight(zone, DateTime.utc(2026, 3, 30));
    expect(end.difference(start).inHours, 23);
  });
}
