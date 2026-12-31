import 'dart:async';

import 'package:admin/data/models/domain/company.dart';
import 'package:admin/ui/core/widgets/watch_builder.dart';
import 'package:admin/app/services.dart';
import 'package:admin/l10n/localization.dart';
import 'package:admin/ui/core/adaptive.dart';
import 'package:admin/ui/core/widgets/content_panel.dart';
import 'package:admin/ui/features/shell/widgets/app_drawer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:timezone/timezone.dart' as tz;

import 'package:admin/ui/features/planner/planner_data.dart';
import 'package:admin/ui/features/planner/planner_editor.dart';
import 'package:admin/ui/features/planner/planner_timeline.dart';

class PlannerScreen extends StatelessWidget {
  const PlannerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = context.read<Services>();
    return ValueListenableBuilder(
      valueListenable: services.auth.session,
      builder: (context, session, _) {
        if (session == null) return const SizedBox.shrink();
        final companyId = session.currentCompanyId;
        if (companyId.isEmpty) {
          return const SizedBox.shrink();
        }
        final identity = (
          session.baseUrl,
          session.accountId,
          session.userId,
          companyId,
        );
        return WatchBuilder<Company?>(
          key: ValueKey(identity),
          cacheKey: identity,
          create: () => services.company.watchCompany(companyId),
          builder: (context, snapshot) => _CompanyPlanner(
            militaryTime:
                snapshot.data?.settings.militaryTime ??
                services
                    .formatterIfReady(companyId)
                    ?.settings
                    .enableMilitaryTime ??
                MediaQuery.alwaysUse24HourFormatOf(context),
            companyId: companyId,
            api: PlannerApi(services.apiClient, () {
              final active = services.auth.session.value;
              return active != null &&
                  services.auth.credentials.value?.companyId == companyId &&
                  (
                        active.baseUrl,
                        active.accountId,
                        active.userId,
                        active.currentCompanyId,
                      ) ==
                      identity;
            }),
          ),
        );
      },
    );
  }
}

class _CompanyPlanner extends StatefulWidget {
  const _CompanyPlanner({
    required this.companyId,
    required this.api,
    required this.militaryTime,
  });
  final String companyId;
  final PlannerApi api;
  final bool militaryTime;

  @override
  State<_CompanyPlanner> createState() => _CompanyPlannerState();
}

class _CompanyPlannerState extends State<_CompanyPlanner> {
  PlannerView _view = PlannerView.weekly;
  late Future<void> _ready = _initialize();
  late tz.Location _zone;
  late DateTime _date;
  late Future<List<PlannerAppointment>> _appointments;
  late List<PlannerChoice> _users;
  late bool _canCreate;
  late String _currentUserId;
  String? _assignee;
  late PlannerCalendar _calendar;
  bool _calendarBusy = false;
  bool _refreshingCalendar = false;
  Timer? _calendarPoll;

  @override
  void dispose() {
    _calendarPoll?.cancel();
    super.dispose();
  }

  bool get _canAdd => _canCreate && _calendar.editing && !_calendarBusy;

  Future<void> _initialize() async {
    final data = await widget.api.options();
    final calendar = await widget.api.calendar();
    if (!mounted) return;
    try {
      _zone = tz.getLocation(data['timezone'] as String);
    } on tz.LocationNotFoundException {
      _zone = tz.UTC;
    }
    _date = civilDate(tz.TZDateTime.now(_zone));
    _users = plannerChoices(data['users']);
    _calendar = calendar;
    _canCreate = data['can_create'] == true;
    _currentUserId = data['current_user_id'] as String;
    _appointments = _load();
    _calendarPoll ??= Timer.periodic(const Duration(seconds: 20), (_) {
      if (!_calendarBusy && (ModalRoute.of(context)?.isCurrent ?? false)) {
        unawaited(_refreshCalendar(background: true));
      }
    });
  }

  ({DateTime start, DateTime end}) get _range {
    final monday = addDays(_date, 1 - _date.weekday);
    final firstOfMonth = DateTime.utc(_date.year, _date.month);
    final firstOfNextMonth = DateTime.utc(_date.year, _date.month + 1);
    return switch (_view) {
      PlannerView.daily => (start: _date, end: addDays(_date, 1)),
      PlannerView.weekly => (start: monday, end: addDays(monday, 7)),
      PlannerView.monthly => (
        start: addDays(firstOfMonth, 1 - firstOfMonth.weekday),
        end: addDays(firstOfNextMonth, (8 - firstOfNextMonth.weekday) % 7),
      ),
    };
  }

  Future<List<PlannerAppointment>> _load() {
    final range = _range;
    return widget.api.appointments(
      zonedMidnight(_zone, range.start),
      zonedMidnight(_zone, range.end),
    );
  }

  void _move(int direction) => setState(() {
    _date = switch (_view) {
      PlannerView.daily => addDays(_date, direction),
      PlannerView.weekly => addDays(_date, 7 * direction),
      PlannerView.monthly => DateTime.utc(_date.year, _date.month + direction),
    };
    _appointments = _load();
  });

  Future<void> _open({
    PlannerAppointment? appointment,
    PlannerInterval? interval,
    bool reschedule = false,
  }) async {
    final now = tz.TZDateTime.now(_zone);
    final hour = _date == civilDate(now)
        ? (now.hour + 1).clamp(0, 23).toInt()
        : 8;
    final start =
        interval?.start ??
        tz.TZDateTime(_zone, _date.year, _date.month, _date.day, hour);
    final result = await showDialog<Object>(
      context: context,
      builder: (context) => PlannerEditor(
        companyId: widget.companyId,
        api: widget.api,
        users: _users,
        currentUserId: _assignee ?? _currentUserId,
        zone: _zone,
        initialStart: start,
        initialEnd: interval?.end ?? start.add(const Duration(hours: 1)),
        appointment: appointment,
        reschedule: reschedule,
        militaryTime: widget.militaryTime,
      ),
    );
    if (!mounted) return;
    if (result == true) {
      await _refreshCalendar();
    } else if (result is PlannerAction && appointment != null) {
      await _action(appointment, result);
    }
  }

  bool _isCurrentCompany() => widget.api.isCurrentCompany();

  Future<void> _persist(Future<void> Function() save) async {
    if (!_isCurrentCompany() || !_calendar.editing || _calendarBusy) return;
    try {
      await save();
      if (mounted && _isCurrentCompany()) {
        await _refreshCalendar();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('planner_change_error'))),
        );
        await _refreshCalendar();
      }
    }
  }

  Future<void> _action(PlannerAppointment item, PlannerAction action) async {
    if (!_isCurrentCompany() || !_calendar.editing || _calendarBusy) return;
    switch (action) {
      case PlannerAction.edit:
        await _open(appointment: item);
      case PlannerAction.reschedule:
        await _open(appointment: item, reschedule: true);
      case PlannerAction.completion:
        await _persist(() => widget.api.setCompleted(item.id, !item.completed));
      case PlannerAction.delete:
        final confirm = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(context.tr('planner_delete_title')),
            content: Text(context.tr('planner_delete_message')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.tr('cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(context.tr('delete')),
              ),
            ],
          ),
        );
        if (mounted && confirm == true) {
          await _persist(() => widget.api.delete(item.id));
        }
    }
  }

  Future<void> _refreshCalendar({bool background = false}) async {
    if (background && _refreshingCalendar) return;
    _refreshingCalendar = true;
    try {
      final calendar = await widget.api.calendar();
      if (!mounted || !_isCurrentCompany() || (background && _calendarBusy)) {
        return;
      }
      final reloadAppointments =
          !background ||
          calendar.editing != _calendar.editing ||
          calendar.publishedActivity != _calendar.publishedActivity;
      setState(() {
        _calendar = calendar;
        if (reloadAppointments) _appointments = _load();
      });
    } catch (_) {
      if (mounted && !background) _calendarError();
    } finally {
      _refreshingCalendar = false;
    }
  }

  void _calendarError() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('planner_calendar_error'))),
    );
  }

  Future<void> _changeCalendar({bool recover = false}) async {
    if (_calendarBusy || !_isCurrentCompany()) return;
    setState(() => _calendarBusy = true);
    try {
      final calendar = await widget.api.calendar();
      if (!mounted || !_isCurrentCompany()) return;
      setState(() => _calendar = calendar);
      if (recover || calendar.editing) {
        final confirmation = recover
            ? calendar.recoverySession
            : calendar.publishPreview;
        if (confirmation == null) return;
        final conflicts = recover
            ? 0
            : calendar.count('confirmation_conflicts');
        final confirm = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              context.tr(
                recover ? 'planner_recover_title' : 'planner_publish_title',
              ),
            ),
            content: recover
                ? Text(context.tr('planner_recover_message'))
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final key in [
                        'created',
                        'updated',
                        'rescheduled',
                        'cancelled',
                      ])
                        Text(
                          '${context.tr('planner_publish_$key')}: ${calendar.count(key)}',
                        ),
                      if (conflicts > 0) ...[
                        const SizedBox(height: 12),
                        Text(
                          '${context.tr('planner_confirmation_conflicts')}: $conflicts',
                        ),
                        Text(context.tr('planner_keep_responses_message')),
                      ],
                    ],
                  ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.tr('cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                  context.tr(
                    recover
                        ? 'planner_recover_action'
                        : conflicts > 0
                        ? 'planner_keep_responses_action'
                        : 'planner_publish_action',
                  ),
                ),
              ),
            ],
          ),
        );
        if (confirm != true || !mounted || !_isCurrentCompany()) return;
        if (recover) {
          await widget.api.recover(confirmation);
        } else {
          await widget.api.publish(
            confirmation,
            keepPublishedResponses: conflicts > 0,
          );
        }
      } else if (calendar.canUnlock) {
        await widget.api.unlock();
      }
    } catch (_) {
      if (mounted) _calendarError();
    } finally {
      if (mounted && _isCurrentCompany()) {
        await _refreshCalendar();
        if (mounted) setState(() => _calendarBusy = false);
      }
    }
  }

  Widget _calendarControls() => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      IconButton(
        tooltip: context.tr(
          _calendar.editing ? 'planner_publish_title' : 'planner_unlock',
        ),
        onPressed: !_calendarBusy && (_calendar.editing || _calendar.canUnlock)
            ? () => _changeCalendar()
            : null,
        icon: Icon(_calendar.editing ? Icons.lock_open : Icons.lock_outline),
      ),
      if (_calendar.editingOwner case final owner?)
        Text(
          context.tr('planner_editing_owner').replaceFirst('{owner}', owner),
        ),
      if (_calendar.editing && _calendar.unpublished > 0)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 8),
          child: Text(
            context
                .tr('planner_unpublished')
                .replaceFirst('{count}', '${_calendar.unpublished}'),
          ),
        ),
      if (_calendar.canRecover)
        IconButton(
          tooltip: context.tr('planner_recover_title'),
          onPressed: _calendarBusy
              ? null
              : () => _changeCalendar(recover: true),
          icon: const Icon(Icons.settings_backup_restore),
        ),
      IconButton(
        tooltip: context.tr('planner_refresh'),
        onPressed: _calendarBusy ? null : _refreshCalendar,
        icon: const Icon(Icons.refresh),
      ),
    ],
  );

  Widget _error(String label, VoidCallback retry) => Center(
    child: TextButton.icon(
      onPressed: retry,
      icon: const Icon(Icons.refresh),
      label: Text(label),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final showDrawer = !Breakpoints.isGlobalNavVisible(context);
    return Scaffold(
      drawer: showDrawer ? const AppDrawer() : null,
      appBar: AppBar(
        leading: showDrawer ? const DrawerHamburger() : null,
        title: Text(context.tr('planner_title')),
      ),
      body: FutureBuilder<void>(
        future: _ready,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _error(
              context.tr('planner_open_error'),
              () => setState(() => _ready = _initialize()),
            );
          }
          return LayoutBuilder(
            builder: (context, constraints) {
              final wide = Breakpoints.isWide(constraints);
              final local = MaterialLocalizations.of(context);
              final range = _range;
              final label = switch (_view) {
                PlannerView.daily => local.formatFullDate(_date),
                PlannerView.weekly =>
                  '${local.formatMediumDate(range.start)} – ${local.formatMediumDate(addDays(range.end, -1))}',
                PlannerView.monthly => local.formatMonthYear(_date),
              };
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: ContentPanel.sideOf(wide: wide),
                    ),
                    child: _calendarControls(),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: ContentPanel.sideOf(wide: wide),
                    ),
                    child: LayoutBuilder(
                      builder: (context, toolbar) {
                        final controls = Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            SegmentedButton<PlannerView>(
                              showSelectedIcon: false,
                              segments: [
                                ButtonSegment(
                                  value: PlannerView.daily,
                                  label: Text(context.tr('planner_daily')),
                                ),
                                ButtonSegment(
                                  value: PlannerView.weekly,
                                  label: Text(context.tr('planner_weekly')),
                                ),
                                ButtonSegment(
                                  value: PlannerView.monthly,
                                  label: Text(context.tr('planner_monthly')),
                                ),
                              ],
                              selected: {_view},
                              onSelectionChanged: (views) => setState(() {
                                _view = views.single;
                                _appointments = _load();
                              }),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: context.tr(
                                    'planner_previous_period',
                                  ),
                                  onPressed: () => _move(-1),
                                  icon: const Icon(Icons.chevron_left),
                                ),
                                TextButton(
                                  onPressed: () => setState(() {
                                    _date = civilDate(tz.TZDateTime.now(_zone));
                                    _appointments = _load();
                                  }),
                                  child: Text(context.tr('today')),
                                ),
                                IconButton(
                                  tooltip: context.tr('planner_next_period'),
                                  onPressed: () => _move(1),
                                  icon: const Icon(Icons.chevron_right),
                                ),
                              ],
                            ),
                            SizedBox(
                              width: 176,
                              child: DropdownButton<String>(
                                isExpanded: true,
                                value: _assignee ?? '',
                                onChanged: (id) => setState(
                                  () => _assignee = id == '' ? null : id,
                                ),
                                items: [
                                  DropdownMenuItem(
                                    value: '',
                                    child: Text(
                                      context.tr('planner_all_users'),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  for (final user in _users)
                                    DropdownMenuItem(
                                      value: user.id,
                                      child: Text(
                                        user.label,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        );
                        if (!_canAdd) return controls;
                        final create = FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(64, 44),
                          ),
                          onPressed: _open,
                          icon: const Icon(Icons.add),
                          label: Text(context.tr('planner_new')),
                        );
                        if (toolbar.maxWidth < 630) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              controls,
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: create,
                              ),
                            ],
                          );
                        }
                        return Row(
                          spacing: 12,
                          children: [
                            Expanded(child: controls),
                            create,
                          ],
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      ContentPanel.sideOf(wide: wide),
                      8,
                      12,
                      0,
                    ),
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Expanded(
                    child: ContentPanel(
                      wide: wide,
                      child: FutureBuilder<List<PlannerAppointment>>(
                        future: _appointments,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState !=
                              ConnectionState.done) {
                            return const Center(
                              child: CircularProgressIndicator(),
                            );
                          }
                          if (snapshot.hasError) {
                            return _error(
                              context.tr('planner_load_error'),
                              () => setState(() => _appointments = _load()),
                            );
                          }
                          final filtered = snapshot.data!
                              .where(
                                (item) =>
                                    _assignee == null ||
                                    item.assignedUserId == _assignee,
                              )
                              .toList();
                          return PlannerTimeline(
                            key: ValueKey((_view, range.start)),
                            view: _view,
                            start: range.start,
                            end: range.end,
                            month: _date.month,
                            zone: _zone,
                            appointments: filtered,
                            onOpen: (item) => _open(appointment: item),
                            onCreate: _canAdd
                                ? (interval) => _open(interval: interval)
                                : null,
                            onScheduleChanged: (item, interval) => _persist(
                              () => widget.api.reschedule(item.id, interval),
                            ),
                            onAction: _action,
                            militaryTime: widget.militaryTime,
                          );
                        },
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
