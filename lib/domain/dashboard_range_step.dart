import 'package:admin/data/models/value/dashboard_filter.dart';
import 'package:admin/data/models/value/date.dart';
import 'package:admin/utils/date_ranges.dart';

/// The period beside [range]: the one before it, or with [forward] the one
/// after, for the dashboard's arrows (invoiceninja/invoiceninja discussion
/// 13244). Null where there is none to go to — All Time, or forward past
/// today, since a period that has not started has nothing to count.
///
/// A range of whole calendar months (a month, a quarter, a year, a fiscal
/// year) moves by that many months, so February follows January whatever their
/// lengths; any other moves by its own number of days, end to end with the
/// last. A step that lands on a preset is that preset, so "This Year" steps
/// back to "Last Year" and keeps rolling with the calendar.
DashboardDateRange? steppedDashboardRange(
  DashboardDateRange range, {
  required bool forward,
  required Date today,
  int firstMonthOfYear = 1,
}) {
  final preset = range is DashboardPresetRange ? range.preset : null;
  if (preset == DashboardDatePreset.allTime) return null;
  final (start, end) = range.resolve(
    today: today,
    firstMonthOfYear: firstMonthOfYear,
  );
  final days = end.differenceInDays(start) + 1;
  if (days < 1) return null;
  // "Last 30 days" is thirty days even on the day it covers a whole month.
  final months = _rollingPresets.contains(preset)
      ? null
      : wholeCalendarMonths(start, end);
  final sign = forward ? 1 : -1;
  final (Date, Date) next;
  if (months != null) {
    final from = DateTime(start.year, start.month + sign * months);
    final to = DateTime(from.year, from.month + months, 0);
    next = (
      Date(from.year, from.month, from.day),
      Date(to.year, to.month, to.day),
    );
  } else {
    next = (start.addDays(sign * days), end.addDays(sign * days));
  }
  if (forward && next.$1.compareTo(today) > 0) return null;

  for (final candidate in months != null ? _calendarPresets : _rollingPresets) {
    final match = DashboardPresetRange(candidate);
    final (s, e) = match.resolve(
      today: today,
      firstMonthOfYear: firstMonthOfYear,
    );
    if (s == next.$1 && e == next.$2) return match;
  }
  return DashboardCustomRange(start: next.$1, end: next.$2);
}

const _rollingPresets = {
  DashboardDatePreset.last7,
  DashboardDatePreset.last30,
  DashboardDatePreset.last365,
};

const _calendarPresets = {
  DashboardDatePreset.thisMonth,
  DashboardDatePreset.lastMonth,
  DashboardDatePreset.thisQuarter,
  DashboardDatePreset.lastQuarter,
  DashboardDatePreset.thisYear,
  DashboardDatePreset.lastYear,
};
