import 'dart:math' as math;

import 'package:admin/app/design_tokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:timezone/timezone.dart' as tz;

import 'planner_data.dart';

DateTime civilDate(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);
DateTime addDays(DateTime date, int days) =>
    DateTime.utc(date.year, date.month, date.day + days);
tz.TZDateTime zonedMidnight(tz.Location zone, DateTime date) =>
    tz.TZDateTime(zone, date.year, date.month, date.day);

typedef _Span = ({PlannerAppointment appointment, double left, double right});

class PlannerTimeline extends StatefulWidget {
  const PlannerTimeline({
    super.key,
    required this.view,
    required this.start,
    required this.end,
    required this.month,
    required this.zone,
    required this.appointments,
    required this.onOpen,
  });

  final PlannerView view;
  final DateTime start, end;
  final int month;
  final tz.Location zone;
  final List<PlannerAppointment> appointments;
  final ValueChanged<PlannerAppointment> onOpen;

  @override
  State<PlannerTimeline> createState() => _PlannerTimelineState();
}

class _PlannerTimelineState extends State<PlannerTimeline> {
  static const _hourWidth = 66.0;
  late final _horizontal = ScrollController(
    initialScrollOffset: widget.view == PlannerView.daily ? 7 * _hourWidth : 0,
  );

  @override
  void dispose() {
    _horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final daily = widget.view == PlannerView.daily;
    final hours = zonedMidnight(
      widget.zone,
      widget.end,
    ).difference(zonedMidnight(widget.zone, widget.start)).inHours;
    final minimum = daily ? hours * _hourWidth : 7 * 92.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.max(minimum, constraints.maxWidth);
        final today = civilDate(tz.TZDateTime.now(widget.zone));
        return SingleChildScrollView(
          child: Scrollbar(
            controller: _horizontal,
            thumbVisibility: width > constraints.maxWidth,
            notificationPredicate: (notification) =>
                notification.metrics.axis == Axis.horizontal,
            child: SingleChildScrollView(
              controller: _horizontal,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                child: Column(
                  children: [
                    if (daily)
                      _strip(
                        context,
                        widget.start,
                        widget.end,
                        hours,
                        width,
                        today,
                      )
                    else
                      for (
                        var start = widget.start;
                        start.isBefore(widget.end);
                        start = addDays(start, 7)
                      )
                        _strip(
                          context,
                          start,
                          addDays(start, 7),
                          7,
                          width,
                          today,
                        ),
                    if (widget.appointments.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No appointments in this period.'),
                      ),
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _strip(
    BuildContext context,
    DateTime start,
    DateTime end,
    int columns,
    double width,
    DateTime today,
  ) {
    final daily = widget.view == PlannerView.daily;
    final monthly = widget.view == PlannerView.monthly;
    final first = zonedMidnight(widget.zone, start);
    final cutoff = zonedMidnight(widget.zone, end);
    final cell = width / columns;
    final rowHeight = monthly ? 30.0 : 44.0;
    final local = MaterialLocalizations.of(context);
    final tokens = context.inTheme;
    final weekday = DateFormat.EEEE(Localizations.localeOf(context).toString());
    final spans = <_Span>[];
    for (final appointment in widget.appointments) {
      if (!appointment.start.isBefore(cutoff) ||
          !appointment.end.isAfter(first))
        continue;
      final clippedStart = appointment.start.isBefore(first)
          ? first
          : appointment.start;
      final clippedEnd = appointment.end.isAfter(cutoff)
          ? cutoff
          : appointment.end;
      final left = daily
          ? clippedStart.difference(first).inMilliseconds /
                Duration.millisecondsPerHour
          : civilDate(tz.TZDateTime.from(clippedStart, widget.zone))
                .difference(start)
                .inDays
                .toDouble();
      final right = daily
          ? clippedEnd.difference(first).inMilliseconds /
                Duration.millisecondsPerHour
          : civilDate(
                  tz.TZDateTime.from(
                    clippedEnd.subtract(const Duration(microseconds: 1)),
                    widget.zone,
                  ),
                ).difference(start).inDays +
                1.0;
      spans.add((appointment: appointment, left: left, right: right));
    }
    spans.sort((a, b) => a.left.compareTo(b.left));
    final laneEnds = <double>[];
    final bars = <Widget>[];
    for (final span in spans) {
      final free = laneEnds.indexWhere((right) => right <= span.left);
      final lane = free < 0 ? laneEnds.length : free;
      if (free < 0) {
        laneEnds.add(span.right);
      } else {
        laneEnds[lane] = span.right;
      }
      final left = span.left * cell;
      bars.add(
        Positioned(
          left: left + 1,
          width: math.max(
            1.0,
            math.min(width - left - 1, (span.right - span.left) * cell - 2),
          ),
          top: 4 + lane * rowHeight,
          height: rowHeight - 4,
          child: _bar(context, span.appointment, compact: monthly),
        ),
      );
    }

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < columns; i++)
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: BoxDecoration(
                      color: !daily && addDays(start, i) == today
                          ? tokens.accentSoft
                          : tokens.surfaceAlt,
                      border: Border(
                        bottom: BorderSide(color: tokens.border),
                        right: BorderSide(color: tokens.border),
                      ),
                    ),
                    child: daily
                        ? Text(
                            local.formatTimeOfDay(
                              TimeOfDay.fromDateTime(
                                tz.TZDateTime.from(
                                  first.add(Duration(hours: i)),
                                  widget.zone,
                                ),
                              ),
                            ),
                            textAlign: TextAlign.center,
                          )
                        : Column(
                            children: [
                              Text(
                                weekday.format(addDays(start, i)),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                local.formatShortMonthDay(addDays(start, i)),
                                style: TextStyle(
                                  color:
                                      monthly &&
                                          addDays(start, i).month !=
                                              widget.month
                                      ? tokens.ink3
                                      : tokens.ink,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
            ],
          ),
          SizedBox(
            height: math.max(
              monthly ? 45.0 : 64.0,
              laneEnds.length * rowHeight + 8,
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: Row(
                    children: [
                      for (var i = 0; i < columns; i++)
                        Expanded(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border(
                                right: BorderSide(color: tokens.border),
                                bottom: BorderSide(color: tokens.border),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                ...bars,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bar(
    BuildContext context,
    PlannerAppointment item, {
    required bool compact,
  }) {
    final tokens = context.inTheme;
    final local = MaterialLocalizations.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = switch (item.confirmation) {
      ConfirmationStatus.notSent => tokens.draft,
      ConfirmationStatus.awaiting => tokens.sent,
      ConfirmationStatus.confirmed =>
        dark ? Colors.lightBlueAccent : Colors.blue.shade800,
      ConfirmationStatus.declined => tokens.overdue,
    };
    String time(DateTime instant) {
      final zoned = tz.TZDateTime.from(instant, widget.zone);
      return local.formatTimeOfDay(TimeOfDay.fromDateTime(zoned));
    }

    final times = '${time(item.start)}–${time(item.end)}';
    final title = item.clientName.isEmpty ? item.description : item.clientName;
    return Tooltip(
      message:
          '$title · ${item.description}\n$times · ${item.confirmation.label}',
      child: Material(
        color: Color.alphaBlend(
          color.withValues(alpha: item.completed ? 0.10 : 0.23),
          tokens.surface,
        ),
        shape: RoundedRectangleBorder(
          side: BorderSide(color: color),
          borderRadius: BorderRadius.circular(4),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => widget.onOpen(item),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${item.completed ? '✓ ' : ''}$title',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                  if (!compact)
                    Text(
                      '$times · ${item.description}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
