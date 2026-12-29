import 'package:admin/l10n/localization.dart';
import 'package:admin/utils/formatting.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:admin/app/design_tokens.dart';
import 'package:flutter/gestures.dart'
    show DragStartBehavior, PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:timezone/timezone.dart' as tz;

import 'package:admin/ui/features/planner/planner_appointment_menu.dart';
import 'package:admin/ui/features/planner/planner_data.dart';

DateTime civilDate(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);
DateTime addDays(DateTime date, int days) =>
    DateTime.utc(date.year, date.month, date.day + days);
tz.TZDateTime zonedMidnight(tz.Location zone, DateTime date) =>
    tz.TZDateTime(zone, date.year, date.month, date.day);

const _quarterHour = Duration(minutes: 15);

// Keep real instants in UTC and use local civil dates only for calendar cells.
DateTime _utcInstant(DateTime value) => DateTime.fromMicrosecondsSinceEpoch(
  value.microsecondsSinceEpoch,
  isUtc: true,
);

class _GridAxis {
  _GridAxis(this.zone, this.start, this.end, {required this.daily})
    : first = _utcInstant(zonedMidnight(zone, start)),
      cutoff = _utcInstant(zonedMidnight(zone, end));

  final tz.Location zone;
  final DateTime start, end, first, cutoff;
  final bool daily;

  double get length => daily
      ? cutoff.difference(first).inMicroseconds / Duration.microsecondsPerHour
      : end.difference(start).inDays.toDouble();

  double _position(DateTime instant, {bool end = false}) {
    if (daily) {
      return instant.difference(first).inMicroseconds /
          Duration.microsecondsPerHour;
    }
    // The end boundary is exclusive. A job ending at midnight does not
    // occupy the following calendar cell.
    final included = end
        ? instant.subtract(const Duration(microseconds: 1))
        : instant;
    final date = civilDate(tz.TZDateTime.from(included, zone));
    return date.difference(start).inDays.toDouble() + (end ? 1 : 0);
  }

  ({double left, double right})? span(PlannerInterval interval) {
    final from = _utcInstant(interval.start);
    final to = _utcInstant(interval.end);
    final clippedStart = from.isBefore(first) ? first : from;
    final clippedEnd = to.isAfter(cutoff) ? cutoff : to;
    if (!clippedStart.isBefore(clippedEnd)) return null;
    return (
      left: _position(clippedStart).clamp(0, length).toDouble(),
      right: _position(clippedEnd, end: true).clamp(0, length).toDouble(),
    );
  }

  DateTime slot(double position) {
    if (!daily) {
      return addDays(
        start,
        position.floor().clamp(0, length.toInt() - 1).toInt(),
      );
    }
    final offset = Duration(minutes: (position * 4).round() * 15);
    final instant = first.add(offset);
    return instant.isAfter(cutoff) ? cutoff : instant;
  }
}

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
  final duration = _utcInstant(
    original.end,
  ).difference(_utcInstant(original.start));
  DateTime shifted(DateTime instant) {
    final local = tz.TZDateTime.from(instant, zone);
    if (daily) {
      final proposed = _utcInstant(
        local,
      ).add(_utcInstant(target).difference(_utcInstant(anchor)));
      final midnight = _utcInstant(
        zonedMidnight(zone, civilDate(tz.TZDateTime.from(proposed, zone))),
      );
      final quarter =
          (proposed.difference(midnight).inMilliseconds /
                  _quarterHour.inMilliseconds)
              .round();
      return midnight.add(Duration(minutes: quarter * 15));
    }
    final days = civilDate(target).difference(civilDate(anchor)).inDays;
    final shifted = tz.TZDateTime(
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
    // A daylight-saving gap must not silently change a calendar resize's time.
    return shifted.hour == local.hour && shifted.minute == local.minute
        ? shifted
        : instant;
  }

  if (target.isAtSameMomentAs(anchor)) return original;
  switch (kind) {
    case PlannerDrag.move:
      final start = shifted(original.start);
      return (start: start, end: start.add(duration));
    case PlannerDrag.start:
      final start = shifted(original.start);
      return (
        start: _utcInstant(start).isBefore(_utcInstant(original.end))
            ? start
            : original.start,
        end: original.end,
      );
    case PlannerDrag.end:
      final end = shifted(original.end);
      return (
        start: original.start,
        end: _utcInstant(end).isAfter(_utcInstant(original.start))
            ? end
            : original.end,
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
    initialScrollOffset: _initialOffset(),
  );

  double _initialOffset() {
    if (!_daily) return 0;
    final axis = _axis(widget.start);
    var hour = 7.0;
    for (final item in widget.appointments) {
      final span = axis.span((start: item.start, end: item.end));
      if (span != null) hour = math.min(hour, span.left.floorToDouble());
    }
    return hour * _hourWidth;
  }

  _GridAxis _axis(DateTime start) => _GridAxis(
    widget.zone,
    start,
    _daily ? widget.end : addDays(start, 7),
    daily: _daily,
  );

  final _grids = <DateTime, GlobalKey>{};
  DateTime? _anchor, _target;
  PlannerAppointment? _dragged;
  PlannerDrag? _dragKind;
  PlannerInterval? _pending;
  PlannerAppointment? _pendingItem;
  final _vertical = ScrollController();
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
      final axis = _axis(entry.key);
      final fraction = (local.dx / box.size.width).clamp(0.0, 1.0);
      closest = axis.slot(fraction * axis.length);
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
      final dayEnd = _axis(widget.start).cutoff;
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
      unawaited(_finish());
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
    _pendingItem = null;
    _dragging = false;
  });

  void _cancelDrag() {
    if (_dragging) _clear();
  }

  void _endDrag() {
    if (_dragging) unawaited(_finish());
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
        _pendingItem = item;
        _saving = true;
      });
      try {
        await widget.onScheduleChanged!(item, interval);
      } finally {
        if (mounted) {
          setState(() {
            _pending = null;
            _pendingItem = null;
            _saving = false;
          });
        }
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
      items: plannerActions(context, item),
    );
    if (mounted && action != null) widget.onAction!(item, action);
  }

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final monthly = widget.view == PlannerView.monthly;
      final axis = _axis(widget.start);
      final minimum = axis.length * (_daily ? _hourWidth : 92);
      final width = math.max(minimum, constraints.maxWidth);
      final today = civilDate(tz.TZDateTime.now(widget.zone));
      final weeks = widget.end.difference(widget.start).inDays ~/ 7;
      return Stack(
        children: [
          Positioned.fill(
            child: Scrollbar(
              controller: _horizontal,
              thumbVisibility: width > constraints.maxWidth,
              notificationPredicate: (event) =>
                  event.metrics.axis == Axis.horizontal,
              child: SingleChildScrollView(
                controller: _horizontal,
                scrollDirection: Axis.horizontal,
                child: MouseRegion(
                  onHover: (event) => _track(event.position),
                  child: SizedBox(
                    width: width,
                    height: constraints.maxHeight,
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _header(
                            context,
                            axis,
                            width,
                            today,
                            weekdaysOnly: monthly,
                          ),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, viewport) {
                                final bottom = width > constraints.maxWidth
                                    ? 10.0
                                    : 0.0;
                                final usable = math.max(
                                  0.0,
                                  viewport.maxHeight - bottom,
                                );
                                return Scrollbar(
                                  controller: _vertical,
                                  child: SingleChildScrollView(
                                    controller: _vertical,
                                    primary: false,
                                    padding: EdgeInsets.only(bottom: bottom),
                                    child: Column(
                                      children: [
                                        if (!monthly)
                                          _strip(context, axis, width, usable)
                                        else
                                          for (
                                            var week = 0;
                                            week < weeks;
                                            week++
                                          )
                                            _strip(
                                              context,
                                              _axis(
                                                addDays(widget.start, week * 7),
                                              ),
                                              width,
                                              math.max(
                                                0.0,
                                                usable / weeks - 34,
                                              ),
                                            ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_anchor != null && _dragged == null)
            PositionedDirectional(
              end: 12,
              bottom: 14,
              child: FilledButton.tonal(
                onPressed: _clear,
                child: Text(context.tr('planner_cancel_selection')),
              ),
            ),
        ],
      );
    },
  );

  Widget _header(
    BuildContext context,
    _GridAxis axis,
    double width,
    DateTime today, {
    bool weekdaysOnly = false,
    bool datesOnly = false,
  }) {
    final tokens = context.inTheme;
    final local = MaterialLocalizations.of(context);
    final weekday = DateFormat.EEEE(Localizations.localeOf(context).toString());
    return Row(
      children: [
        for (var i = 0; i < axis.length.ceil(); i++)
          SizedBox(
            width: width * math.min(1.0, axis.length - i) / axis.length,
            child: Container(
              height: axis.daily || weekdaysOnly || datesOnly ? 34 : 50,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color:
                    !axis.daily &&
                        !weekdaysOnly &&
                        addDays(axis.start, i) == today
                    ? tokens.accentSoft
                    : tokens.surfaceAlt,
                border: Border(
                  bottom: BorderSide(color: tokens.border),
                  right: BorderSide(color: tokens.border),
                ),
              ),
              child: axis.daily
                  ? Text(
                      _time(context, axis.first.add(Duration(hours: i))),
                      maxLines: 1,
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!datesOnly)
                          Text(
                            weekday.format(addDays(axis.start, i)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        if (!weekdaysOnly)
                          Text(
                            datesOnly
                                ? local.formatDecimal(
                                    addDays(axis.start, i).day,
                                  )
                                : local.formatShortMonthDay(
                                    addDays(axis.start, i),
                                  ),
                            style: TextStyle(
                              color:
                                  datesOnly &&
                                      addDays(axis.start, i).month !=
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
    );
  }

  Widget _strip(
    BuildContext context,
    _GridAxis axis,
    double width,
    double minHeight,
  ) {
    final monthly = widget.view == PlannerView.monthly;
    final cell = width / axis.length;
    final rowHeight = monthly ? 30.0 : 44.0;
    final tokens = context.inTheme;
    final interval = _preview;
    final selection = interval == null ? null : axis.span(interval);
    final activeItem = _dragged ?? _pendingItem;
    var activeLane = 0;
    final spans = <_Span>[];
    for (final appointment in widget.appointments) {
      final span = axis.span((start: appointment.start, end: appointment.end));
      if (span != null) {
        spans.add((
          appointment: appointment,
          left: span.left,
          right: span.right,
        ));
      }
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
      final moving = span.appointment.id == activeItem?.id;
      if (moving) activeLane = lane;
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
          child: Opacity(
            opacity: moving ? 0 : 1,
            child: _bar(
              context,
              span.appointment,
              compact: monthly,
              width: barWidth,
              startVisible: !_utcInstant(
                span.appointment.start,
              ).isBefore(axis.first),
              endVisible: !_utcInstant(
                span.appointment.end,
              ).isAfter(axis.cutoff),
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        if (monthly)
          _header(
            context,
            axis,
            width,
            civilDate(tz.TZDateTime.now(widget.zone)),
            datesOnly: true,
          ),
        SizedBox(
          height: math.max(
            math.max(minHeight, monthly ? 45.0 : 64.0),
            laneEnds.length * rowHeight + 8,
          ),
          child: Stack(
            key: _grids.putIfAbsent(axis.start, GlobalKey.new),
            children: [
              Positioned.fill(child: _emptyGrid(context, axis, width)),
              ...bars,
              if (selection != null && interval != null)
                Positioned(
                  left: selection.left * cell + 1,
                  width: math.max(
                    1.0,
                    (selection.right - selection.left) * cell - 2,
                  ),
                  top: 4 + activeLane * rowHeight,
                  height: rowHeight - 4,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.accentSoft,
                        border: Border.all(color: tokens.accent, width: 2),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Align(
                        alignment: Alignment.center,
                        child: Text(
                          _previewLabel(context, interval),
                          textAlign: TextAlign.center,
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
    );
  }

  Widget _emptyGrid(BuildContext context, _GridAxis axis, double width) {
    final tokens = context.inTheme;
    final grid = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < axis.length.ceil(); i++)
          SizedBox(
            width: width * math.min(1.0, axis.length - i) / axis.length,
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

  String _previewLabel(BuildContext context, PlannerInterval interval) {
    if (_daily) {
      return '${_time(context, interval.start)}–${_time(context, interval.end)}';
    }
    final local = MaterialLocalizations.of(context);
    final start = civilDate(tz.TZDateTime.from(interval.start, widget.zone));
    final end = civilDate(tz.TZDateTime.from(interval.end, widget.zone));
    final first = local.formatShortMonthDay(start);
    return start == end ? first : '$first – ${local.formatShortMonthDay(end)}';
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
    final color = plannerBarColor(context, item.confirmation);
    final times = '${_time(context, item.start)}–${_time(context, item.end)}';
    final duration = context.tr('planner_duration', {
      'value': formatDuration(
        item.end.difference(item.start),
        showSeconds: false,
      ),
    });
    final title = item.clientName.isEmpty ? item.description : item.clientName;
    final draggable = item.canEdit && widget.onScheduleChanged != null;
    final edge = math.min(10.0, width / 4);
    final showMenuButton =
        item.canEdit && widget.onAction != null && width >= 78;
    return Tooltip(
      message:
          '$title · ${item.description}\n$times · $duration · ${context.tr(item.confirmation.labelKey)}',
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
                if (width >= 44)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 2),
                    child: plannerConfirmationIcon(context, item.confirmation),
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
                      tooltip: context.tr('planner_actions'),
                      padding: EdgeInsets.zero,
                      iconSize: 16,
                      itemBuilder: (_) => plannerActions(context, item),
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
