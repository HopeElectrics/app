import '../../../_localization_helper.dart';

import 'package:admin/app/design_tokens.dart';
import 'package:admin/ui/features/planner/planner_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'native date and time fields are visible and editable (dark: $dark)',
      (tester) async {
        final theme = ThemeData(
          brightness: dark ? Brightness.dark : Brightness.light,
          extensions: [dark ? InTheme.dark : InTheme.light],
        );
        TimeOfDay? changed;
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [SyncLocalizationDelegate()],
            theme: theme,
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: dark ? 280 : 460,
                  child: PlannerDateTimeFields(
                    start: DateTime(2026, 12, 28, 8),
                    end: DateTime(2026, 12, 28, 10),
                    onChanged: (_, time, {required bool start}) {
                      if (start) changed = time;
                    },
                  ),
                ),
              ),
            ),
          ),
        );

        for (final label in [
          'Start date',
          'Start time',
          'End date',
          'End time',
        ]) {
          final field = find.byWidgetPredicate(
            (widget) =>
                widget is TextField && widget.decoration?.labelText == label,
          );
          expect(field, findsOneWidget);
          expect(tester.getSize(field).width, greaterThan(100));
          expect(tester.widget<TextField>(field).enabled, isTrue);
        }
        final startTime = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.labelText == 'Start time',
        );
        await tester.enterText(startTime, '09:15');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(changed, const TimeOfDay(hour: 9, minute: 15));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
