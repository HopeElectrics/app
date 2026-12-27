import 'package:admin/app/services.dart';
import 'package:admin/l10n/localization.dart';
import 'package:admin/ui/core/adaptive.dart';
import 'package:admin/ui/core/widgets/content_panel.dart';
import 'package:admin/ui/features/shell/widgets/app_drawer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:timezone/timezone.dart' as tz;

import 'planner_data.dart';
import 'planner_editor.dart';
import 'planner_timeline.dart';

class PlannerScreen extends StatelessWidget {
  const PlannerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = context.read<Services>();
    return ValueListenableBuilder(
      valueListenable: services.auth.session,
      builder: (context, session, _) {
        final companyId = session?.currentCompanyId;
        if (companyId == null || companyId.isEmpty)
          return const SizedBox.shrink();
        return _CompanyPlanner(
          key: ValueKey(companyId),
          companyId: companyId,
          api: PlannerApi(services.apiClient),
        );
      },
    );
  }
}

class _CompanyPlanner extends StatefulWidget {
  const _CompanyPlanner({
    super.key,
    required this.companyId,
    required this.api,
  });
  final String companyId;
  final PlannerApi api;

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

  Future<void> _initialize() async {
    final data = await widget.api.options();
    if (!mounted) return;
    try {
      _zone = tz.getLocation(data['timezone'] as String);
    } on tz.LocationNotFoundException {
      _zone = tz.UTC;
    }
    _date = civilDate(tz.TZDateTime.now(_zone));
    _users = plannerChoices(data['users']);
    _canCreate = data['can_create'] == true;
    _currentUserId = data['current_user_id'] as String;
    _appointments = _load();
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

  Future<void> _open([PlannerAppointment? appointment]) async {
    final now = tz.TZDateTime.now(_zone);
    final hour = _date == civilDate(now) ? now.hour + 1 : 8;
    final changed = await showDialog<bool>(
      context: context,
      builder: (context) => PlannerEditor(
        companyId: widget.companyId,
        api: widget.api,
        users: _users,
        currentUserId: _assignee ?? _currentUserId,
        zone: _zone,
        initialStart: tz.TZDateTime(
          _zone,
          _date.year,
          _date.month,
          _date.day,
          hour,
        ),
        appointment: appointment,
      ),
    );
    if (mounted && changed == true) setState(() => _appointments = _load());
  }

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
        title: const Text('Planner'),
      ),
      body: FutureBuilder<void>(
        future: _ready,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _error(
              'Could not open Planner. Retry',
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
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SegmentedButton<PlannerView>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: PlannerView.daily,
                              label: Text('Daily'),
                            ),
                            ButtonSegment(
                              value: PlannerView.weekly,
                              label: Text('Weekly'),
                            ),
                            ButtonSegment(
                              value: PlannerView.monthly,
                              label: Text('Monthly'),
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
                              tooltip: 'Previous period',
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
                              tooltip: 'Next period',
                              onPressed: () => _move(1),
                              icon: const Icon(Icons.chevron_right),
                            ),
                          ],
                        ),
                        DropdownButton<String>(
                          value: _assignee ?? '',
                          onChanged: (id) =>
                              setState(() => _assignee = id == '' ? null : id),
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Text('All assigned users'),
                            ),
                            for (final user in _users)
                              DropdownMenuItem(
                                value: user.id,
                                child: Text(user.label),
                              ),
                          ],
                        ),
                        if (_canCreate)
                          FilledButton.icon(
                            onPressed: _open,
                            icon: const Icon(Icons.add),
                            label: const Text('Schedule'),
                          ),
                      ],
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
                              'Could not load appointments. Retry',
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
                            onOpen: _open,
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
