// The dashboard's arrows: one period back or forward
// (invoiceninja/invoiceninja discussion 13244).

import 'package:flutter_test/flutter_test.dart';

import 'package:admin/data/models/value/dashboard_filter.dart';
import 'package:admin/data/models/value/date.dart';
import 'package:admin/domain/dashboard_range_step.dart';

void main() {
  const today = Date(2026, 12, 26);

  String show(DashboardDateRange? r) => switch (r) {
    null => 'none',
    DashboardPresetRange(:final preset) => preset.name,
    DashboardCustomRange(:final start, :final end) =>
      '${start.toIso()}..${end.toIso()}',
  };

  DashboardDateRange? step(
    DashboardDateRange range, {
    bool forward = false,
    int firstMonthOfYear = 1,
    Date on = today,
  }) => steppedDashboardRange(
    range,
    forward: forward,
    today: on,
    firstMonthOfYear: firstMonthOfYear,
  );

  DashboardPresetRange preset(DashboardDatePreset p) => DashboardPresetRange(p);
  DashboardCustomRange custom(Date s, Date e) =>
      DashboardCustomRange(start: s, end: e);

  test('this year goes back to last year, then to the year before', () {
    final last = step(preset(DashboardDatePreset.thisYear));
    expect(show(last), 'lastYear');
    expect(show(step(last!)), '2024-01-01..2024-12-31');
  });

  test('a year is the company\'s own', () {
    final last = step(
      preset(DashboardDatePreset.thisYear),
      firstMonthOfYear: 4,
    );
    expect(show(last), 'lastYear');
    expect(show(step(last!, firstMonthOfYear: 4)), '2024-04-01..2025-03-31');
  });

  test('months of different lengths follow each other whole', () {
    final last = step(preset(DashboardDatePreset.thisMonth));
    expect(show(last), 'lastMonth');
    expect(show(step(last!)), '2026-10-01..2026-10-31');
    expect(
      show(step(custom(const Date(2026, 3, 1), const Date(2026, 3, 31)))),
      '2026-02-01..2026-02-28',
    );
    expect(
      show(
        step(
          custom(const Date(2024, 1, 1), const Date(2024, 1, 31)),
          forward: true,
        ),
      ),
      '2024-02-01..2024-02-29',
    );
  });

  test('a quarter moves by a quarter', () {
    final last = step(preset(DashboardDatePreset.thisQuarter));
    expect(show(last), 'lastQuarter');
    expect(show(step(last!)), '2026-04-01..2026-06-30');
  });

  test('a run of days moves by its own length, end to end', () {
    expect(
      show(step(preset(DashboardDatePreset.last7))),
      '2026-12-13..2026-12-19',
    );
    expect(
      show(step(custom(const Date(2026, 3, 10), const Date(2026, 3, 12)))),
      '2026-03-07..2026-03-09',
    );
  });

  test('last 30 days is thirty days on a day it covers a whole month', () {
    expect(
      show(
        step(preset(DashboardDatePreset.last30), on: const Date(2026, 11, 30)),
      ),
      '2026-10-02..2026-10-31',
    );
  });

  test('back and forward again ends where it began', () {
    for (final p in kRangePickerPresets) {
      if (p == DashboardDatePreset.allTime) continue;
      final back = step(preset(p))!;
      expect(show(step(back, forward: true)), p.name, reason: p.name);
    }
  });

  test('forward stops at the period holding today', () {
    for (final p in [
      DashboardDatePreset.last7,
      DashboardDatePreset.last30,
      DashboardDatePreset.last365,
      DashboardDatePreset.thisMonth,
      DashboardDatePreset.thisQuarter,
      DashboardDatePreset.thisYear,
    ]) {
      expect(step(preset(p), forward: true), isNull, reason: p.name);
    }
  });

  test('all time has no period beside it', () {
    final all = preset(DashboardDatePreset.allTime);
    expect(step(all), isNull);
    expect(step(all, forward: true), isNull);
  });
}
