import 'package:admin/app/design_tokens.dart';
import 'package:admin/ui/features/planner/planner_data.dart';
import 'package:admin/ui/features/planner/planner_timeline.dart';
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

  test('company midnight follows daylight saving changes', () {
    final zone = tz.getLocation('Europe/Bucharest');
    final start = zonedMidnight(zone, DateTime.utc(2026, 3, 29));
    final end = zonedMidnight(zone, DateTime.utc(2026, 3, 30));
    expect(end.difference(start).inHours, 23);
  });
}
