import 'dart:math' as math;

import 'package:admin/app/design_tokens.dart';
import 'package:flutter/gestures.dart'
    show DragStartBehavior, PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:timezone/timezone.dart' as tz;

import 'planner_appointment_menu.dart';
import 'planner_data.dart';

DateTime civilDate(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);
DateTime addDays(DateTime date, int days) =>
    DateTime.utc(date.year, date.month, date.day + days);
tz.TZDateTime zonedMidnight(tz.Location zone, DateTime date) =>
    tz.TZDateTime(zone, date.year, date.month, date.day);

const _quarterHour = Duration(minutes: 15);

enum PlannerDrag { move, start, end }

/// Calendar gestures move whole civil days. Only daily gestures change the
/// clock time, in quarter-hour increments.
PlannerInterval dragPlannerInterval({
  required PlannerInterval original,
  required DateTime anchor,
  required DateTime target,
  required PlannerDrag kind,
  required tz.Location zone,
  required bool daily,
}) {
  final duration = original.end.difference(original.start);
  DateTime shifted(DateTime instant) {
    final local = tz.TZDateTime.from(instant, zone);
    if (daily) {
      final proposed = local.add(target.difference(anchor));
      final midnight = zonedMidnight(
        zone,
        civilDate(tz.TZDateTime.from(proposed, zone)),
      );
      final quarter =
          (proposed.difference(midnight).inMilliseconds /
                  _quarterHour.inMilliseconds)
              .round();
      return midnight.add(Duration(minutes: quarter * 15));
    }
    final days = civilDate(target).difference(civilDate(anchor)).inDays;
    return tz.TZDateTime(
      zone,
      local.year,
      local.month,
      local.day + days,
      local.hour,
      local.minute,
      local.second,
      local.millisecond,
      local.microsecond,
    );
  }

  if (target.isAtSameMomentAs(anchor)) return original;
  switch (kind) {
    case PlannerDrag.move:
      final start = shifted(original.start);
      return (start: start, end: start.add(duration));
    case PlannerDrag.start:
      final start = shifted(original.start);
      return (
        start: start.isBefore(original.end) ? start : original.start,
        end: original.end,
      );
    case PlannerDrag.end:
      final end = shifted(original.end);
      return (
        start: original.start,
        end: end.isAfter(original.start) ? end : original.end,
      );
  }
}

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
    this.onCreate,
    this.onScheduleChanged,
    this.onAction,
    this.militaryTime = true,
  });

  final PlannerView view;
  final DateTime start, end;
  final int month;
  final tz.Location zone;
  final List<PlannerAppointment> appointments;
  final ValueChanged<PlannerAppointment> onOpen;
  final ValueChanged<PlannerInterval>? onCreate;
  final Future<void> Function(PlannerAppointment, PlannerInterval)?
  onScheduleChanged;
  final void Function(PlannerAppointment, PlannerAction)? onAction;
  final bool militaryTime;

  @override
  State<PlannerTimeline> createState() => _PlannerTimelineState();
}

class _PlannerTimelineState extends State<PlannerTimeline> {
  static const _hourWidth = 66.0;
  late final _horizontal = ScrollController(
    initialScrollOffset: widget.view == PlannerView.daily ? 7 * _hourWidth : 0,
  );

  final _grids = <DateTime, GlobalKey>{};
  DateTime? _anchor, _target;
  PlannerAppointment? _dragged;
  PlannerDrag? _dragKind;
  PlannerInterval? _pending;
  bool _saving = false;
  bool _dragging = false;

  bool get _daily => widget.view == PlannerView.daily;

  DateTime? _slotAt(Offset global) {
    DateTime? closest;
    var distance = double.infinity;
    for (final entry in _grids.entries) {
      final box = entry.value.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final local = box.globalToLocal(global);
      final gap = math.max(
        0.0,
        math.max(-local.dy, local.dy - box.size.height),
      );
      if (gap >= distance) continue;
      distance = gap;
      final fraction = (local.dx / box.size.width).clamp(0.0, 1.0);
      final first = zonedMidnight(widget.zone, entry.key);
      if (_daily) {
        final count =
            zonedMidnight(
              widget.zone,
              widget.end,
            ).difference(first).inMinutes ~/
            15;
        closest = first.add(Duration(minutes: (fraction * count).round() * 15));
      } else {
        closest = addDays(entry.key, math.min(6, (fraction * 7).floor()));
      }
    }
    return closest;
  }

  PlannerInterval? get _preview {
    final anchor = _anchor;
    final target = _target;
    if (anchor == null || target == null) return _pending;
    final item = _dragged;
    if (item != null) {
      return dragPlannerInterval(
        original: (start: item.start, end: item.end),
        anchor: anchor,
        target: target,
        kind: _dragKind!,
        zone: widget.zone,
        daily: _daily,
      );
    }
    final low = anchor.isBefore(target) ? anchor : target;
    final high = anchor.isAfter(target) ? anchor : target;
    if (_daily) {
      final dayEnd = zonedMidnight(widget.zone, widget.end);
      final start = low.isAtSameMomentAs(dayEnd)
          ? low.subtract(_quarterHour)
          : low;
      return (
        start: start,
        end: high.isAfter(start) ? high : start.add(_quarterHour),
      );
    }
    return (
      start: tz.TZDateTime(widget.zone, low.year, low.month, low.day, 8),
      end: tz.TZDateTime(widget.zone, high.year, high.month, high.day, 17),
    );
  }

  void _start(
    Offset position, {
    PlannerAppointment? item,
    PlannerDrag? kind,
    bool drag = false,
  }) {
    if (_saving || (item == null && widget.onCreate == null)) return;
    final slot = _slotAt(position);
    if (slot == null) return;
    setState(() {
      _dragging = drag;
      _anchor = _target = slot;
      _dragged = item;
      _dragKind = kind;
    });
  }

  void _track(Offset position) {
    if (_anchor == null || _saving) return;
    final slot = _slotAt(position);
    if (slot != null && slot != _target) setState(() => _target = slot);
  }

  void _tap(Offset position, [PlannerAppointment? item]) {
    if (_saving) return;
    if (_anchor != null && _dragged == null) {
      _track(position);
      _finish();
    } else if (item != null) {
      widget.onOpen(item);
    } else {
      _start(position);
    }
  }

  void _clear() => setState(() {
    _anchor = _target = null;
    _dragged = null;
    _dragKind = null;
    _pending = null;
    _dragging = false;
  });

  void _cancelDrag() {
    if (_dragging) _clear();
  }

  void _endDrag() {
    if (_dragging) _finish();
  }

  Future<void> _finish() async {
    final interval = _preview;
    final item = _dragged;
    _clear();
    if (interval == null) return;
    if (item == null) {
      widget.onCreate?.call(interval);
    } else if ((!interval.start.isAtSameMomentAs(item.start) ||
            !interval.end.isAtSameMomentAs(item.end)) &&
        widget.onScheduleChanged != null) {
      setState(() {
        _pending = interval;
        _saving = true;
      });
      try {
        await widget.onScheduleChanged!(item, interval);
      } finally {
        if (mounted)
          setState(() {
            _pending = null;
            _saving = false;
          });
      }
    }
  }

  Future<void> _menu(PlannerAppointment item, Offset position) async {
    if (!item.canEdit || widget.onAction == null || _saving) return;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final point = overlay.globalToLocal(position);
    final action = await showMenu<PlannerAction>(
      context: context,
      position: RelativeRect.fromSize(point & Size.zero, overlay.size),
      items: plannerActions(item),
    );
    if (mounted && action != null) widget.onAction!(item, action);
  }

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
              child: MouseRegion(
                onHover: (event) => _track(event.position),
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
                      if (_anchor != null && _dragged == null)
                        TextButton(
                          onPressed: _clear,
                          child: const Text('Cancel selection'),
                        )
                      else if (widget.onCreate != null)
                        const Padding(
                          padding: EdgeInsets.all(8),
                          child: Text(
                            'Click a start and end, or drag an empty interval.',
                          ),
                        ),
                      const SizedBox(height: 12),
                    ],
                  ),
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
    ({double left, double right})? positions(DateTime from, DateTime to) {
      if (!from.isBefore(cutoff) || !to.isAfter(first)) return null;
      final clippedStart = from.isBefore(first) ? first : from;
      final clippedEnd = to.isAfter(cutoff) ? cutoff : to;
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
      return (left: left, right: right);
    }

    final interval = _preview;
    final selection = interval == null
        ? null
        : positions(interval.start, interval.end);
    final spans = <_Span>[];
    for (final appointment in widget.appointments) {
      final span = positions(appointment.start, appointment.end);
      if (span != null)
        spans.add((
          appointment: appointment,
          left: span.left,
          right: span.right,
        ));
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
      final barWidth = math.max(
        1.0,
        math.min(width - left - 1, (span.right - span.left) * cell - 2),
      );
      bars.add(
        Positioned(
          key: ValueKey(span.appointment.id),
          left: left + 1,
          width: barWidth,
          top: 4 + lane * rowHeight,
          height: rowHeight - 4,
          child: _bar(
            context,
            span.appointment,
            compact: monthly,
            width: barWidth,
            startVisible: !span.appointment.start.isBefore(first),
            endVisible: !span.appointment.end.isAfter(cutoff),
          ),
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
                            _time(context, first.add(Duration(hours: i))),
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
              key: _grids.putIfAbsent(start, GlobalKey.new),
              children: [
                Positioned.fill(child: _emptyGrid(context, columns)),
                ...bars,
                if (selection != null && interval != null)
                  Positioned(
                    left: selection.left * cell,
                    width: math.max(
                      1.0,
                      (selection.right - selection.left) * cell,
                    ),
                    top: 2,
                    bottom: 2,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: tokens.accent.withValues(alpha: 0.18),
                          border: Border.all(color: tokens.accent, width: 2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: Text(
                            '${_time(context, interval.start)}–${_time(context, interval.end)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: tokens.ink),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyGrid(BuildContext context, int columns) {
    final tokens = context.inTheme;
    final grid = Row(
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
    );
    if (widget.onCreate == null) return grid;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) => _tap(details.globalPosition),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        supportedDevices: const {
          PointerDeviceKind.mouse,
          PointerDeviceKind.stylus,
        },
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: (details) => _start(details.globalPosition, drag: true),
        onPanUpdate: (details) => _track(details.globalPosition),
        onPanEnd: (_) => _endDrag(),
        onPanCancel: _cancelDrag,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          supportedDevices: const {PointerDeviceKind.touch},
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: (details) =>
              _start(details.globalPosition, drag: true),
          onHorizontalDragUpdate: (details) => _track(details.globalPosition),
          onHorizontalDragEnd: (_) => _endDrag(),
          onHorizontalDragCancel: _cancelDrag,
          child: MouseRegion(cursor: SystemMouseCursors.precise, child: grid),
        ),
      ),
    );
  }

  String _time(BuildContext context, DateTime instant) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(tz.TZDateTime.from(instant, widget.zone)),
        alwaysUse24HourFormat: widget.militaryTime,
      );

  Widget _bar(
    BuildContext context,
    PlannerAppointment item, {
    required bool compact,
    required double width,
    required bool startVisible,
    required bool endVisible,
  }) {
    final tokens = context.inTheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = switch (item.confirmation) {
      ConfirmationStatus.notSent => tokens.draft,
      ConfirmationStatus.awaiting => tokens.sent,
      ConfirmationStatus.confirmed =>
        dark ? Colors.lightBlueAccent : Colors.blue.shade800,
      ConfirmationStatus.declined => tokens.overdue,
    };
    final times = '${_time(context, item.start)}–${_time(context, item.end)}';
    final title = item.clientName.isEmpty ? item.description : item.clientName;
    final draggable = item.canEdit && widget.onScheduleChanged != null;
    final edge = math.min(10.0, width / 4);
    final showMenuButton =
        item.canEdit && widget.onAction != null && width >= 78;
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
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: (details) => _tap(details.globalPosition, item),
          onSecondaryTapUp: (details) => _menu(item, details.globalPosition),
          onLongPressStart: (details) => _menu(item, details.globalPosition),
          onPanStart: !draggable
              ? null
              : (details) => _start(
                  details.globalPosition,
                  item: item,
                  drag: true,
                  kind: startVisible && details.localPosition.dx <= edge
                      ? PlannerDrag.start
                      : endVisible && details.localPosition.dx >= width - edge
                      ? PlannerDrag.end
                      : PlannerDrag.move,
                ),
          onPanUpdate: !draggable
              ? null
              : (details) => _track(details.globalPosition),
          onPanEnd: !draggable ? null : (_) => _endDrag(),
          onPanCancel: !draggable ? null : _cancelDrag,
          child: MouseRegion(
            cursor: draggable
                ? SystemMouseCursors.grab
                : SystemMouseCursors.click,
            child: Row(
              children: [
                if (draggable && startVisible)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: SizedBox(
                      width: edge,
                      child: Center(
                        child: ColoredBox(
                          color: color,
                          child: const SizedBox(width: 1, height: 12),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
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
                if (showMenuButton)
                  SizedBox(
                    width: 26,
                    child: PopupMenuButton<PlannerAction>(
                      tooltip: 'Appointment actions',
                      padding: EdgeInsets.zero,
                      iconSize: 16,
                      itemBuilder: (_) => plannerActions(item),
                      onSelected: (action) => widget.onAction!(item, action),
                    ),
                  ),
                if (draggable && endVisible)
                  MouseRegion(
                    cursor: SystemMouseCursors.resizeLeftRight,
                    child: SizedBox(
                      width: edge,
                      child: Center(
                        child: ColoredBox(
                          color: color,
                          child: const SizedBox(width: 1, height: 12),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
