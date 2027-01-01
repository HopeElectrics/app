import 'package:admin/app/design_tokens.dart';
import 'package:admin/app/services.dart';
import 'package:admin/data/models/domain/client.dart';
import 'package:admin/data/services/api_exception.dart';
import 'package:admin/l10n/localization.dart';
import 'package:admin/ui/core/widgets/client_picker_field.dart';
import 'package:admin/ui/core/widgets/field_label.dart';
import 'package:admin/ui/core/widgets/in_date_field.dart';
import 'package:admin/ui/core/widgets/in_time_field.dart';
import 'package:admin/ui/core/widgets/searchable_dropdown_field.dart';
import 'package:admin/utils/formatting.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import 'package:admin/ui/features/planner/planner_appointment_menu.dart';
import 'package:admin/ui/features/planner/planner_data.dart';

class PlannerEditor extends StatefulWidget {
  const PlannerEditor({
    super.key,
    required this.companyId,
    required this.api,
    required this.users,
    required this.currentUserId,
    required this.zone,
    required this.initialStart,
    required this.initialEnd,
    this.reschedule = false,
    this.appointment,
    this.militaryTime,
  });

  final String companyId, currentUserId;
  final PlannerApi api;
  final List<PlannerChoice> users;
  final tz.Location zone;
  final DateTime initialStart, initialEnd;
  final bool reschedule;
  final bool? militaryTime;
  final PlannerAppointment? appointment;

  @override
  State<PlannerEditor> createState() => _PlannerEditorState();
}

class _PlannerEditorState extends State<PlannerEditor> {
  late final _id = widget.appointment?.id ?? const Uuid().v4();
  late final _description = TextEditingController(
    text: widget.appointment?.description,
  );
  late String? _clientId = widget.appointment?.clientId;
  late String? _contactId = widget.appointment?.clientContactId;
  late String? _assignee = widget.appointment == null
      ? widget.currentUserId
      : widget.appointment!.assignedUserId;
  late final _references = <String, String?>{
    'project_id': widget.appointment?.projectId,
    'quote_id': widget.appointment?.quoteId,
    'task_id': widget.appointment?.taskId,
  };
  late DateTime _start = tz.TZDateTime.from(
    widget.appointment?.start ?? widget.initialStart,
    widget.zone,
  );
  late DateTime _end = tz.TZDateTime.from(
    widget.appointment?.end ?? widget.initialEnd,
    widget.zone,
  );
  late var _confirmation =
      widget.appointment?.confirmation ?? ConfirmationStatus.notSent;
  Future<Map<String, dynamic>>? _options;
  Future<List<PlannerActivity>>? _activity;
  bool _busy = false;
  String? _error;

  bool get _editable => widget.appointment?.canEdit ?? true;

  @override
  void initState() {
    super.initState();
    if (widget.appointment case final appointment? when !widget.reschedule) {
      _activity = widget.api.activity(appointment.id);
    }
    if (_clientId != null && _editable && !widget.reschedule) {
      _options = widget.api.options(clientId: _clientId);
    }
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  void _selectClient(Client? client) {
    if (_busy || client?.id == _clientId) return;
    setState(() {
      _clientId = client?.id;
      _contactId = null;
      _references.updateAll((_, _) => null);
      _options = _clientId == null
          ? null
          : widget.api.options(clientId: _clientId);
    });
  }

  void _setDateTime(DateTime date, TimeOfDay time, {required bool start}) {
    final existing = start ? _start : _end;
    if (existing.year == date.year &&
        existing.month == date.month &&
        existing.day == date.day &&
        existing.hour == time.hour &&
        existing.minute == time.minute) {
      return;
    }
    final chosen = tz.TZDateTime(
      widget.zone,
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (chosen.hour != time.hour || chosen.minute != time.minute) {
      setState(() => _error = context.tr('planner_clock_gap'));
      return;
    }
    setState(() {
      _error = null;
      if (start) {
        _start = chosen;
      } else {
        _end = chosen;
      }
    });
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    await Future<void>.delayed(Duration.zero);
    if (!mounted || _busy) return;
    if (!widget.reschedule &&
        (_clientId == null ||
            _assignee == null ||
            _description.text.trim().isEmpty)) {
      setState(() => _error = context.tr('planner_required_fields'));
      return;
    }
    if (_end.microsecondsSinceEpoch <= _start.microsecondsSinceEpoch) {
      setState(() => _error = context.tr('planner_invalid_range'));
      return;
    }
    if (widget.reschedule) {
      await _submit(
        () => widget.api.reschedule(_id, (start: _start, end: _end)),
      );
      return;
    }
    final item = widget.appointment;
    final originalReferences = {
      'project_id': item?.projectId,
      'quote_id': item?.quoteId,
      'task_id': item?.taskId,
    };
    await _submit(
      () => widget.api.save(_id, {
        if (_clientId != item?.clientId) 'client_id': _clientId,
        if (_contactId != item?.clientContactId)
          'client_contact_id': _contactId,
        if (_assignee != item?.assignedUserId) 'assigned_user_id': _assignee,
        for (final reference in _references.entries)
          if (reference.value != originalReferences[reference.key])
            reference.key: reference.value,
        'description': _description.text.trim(),
        'starts_at': _start.toUtc().toIso8601String(),
        'ends_at': _end.toUtc().toIso8601String(),
        if (item == null || _confirmation != item.confirmation)
          'confirmation_status': _confirmation.code,
        if (item == null) 'completed': false,
      }, create: item == null),
    );
  }

  Future<void> _submit(Future<void> Function() action) async {
    if (_busy) return;
    if (context.read<Services>().auth.session.value?.currentCompanyId !=
        widget.companyId) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await action();
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is ValidationException
            ? error.fieldErrors.values.expand((messages) => messages).join('\n')
            : context.tr('planner_save_error');
      });
    }
  }

  Widget _choiceField(
    String label,
    List<PlannerChoice> choices,
    String? id,
    ValueChanged<String?> onChanged, {
    bool clearable = true,
  }) {
    return SearchableDropdownField<PlannerChoice>(
      label: label,
      items: choices,
      initialValue: choices.where((choice) => choice.id == id).firstOrNull,
      displayString: (choice) => choice.label,
      idOf: (choice) => choice.id,
      onChanged: (choice) => onChanged(choice?.id),
      clearable: clearable,
      emptyHintKey: 'no_results',
    );
  }

  @override
  Widget build(BuildContext context) {
    final formatter = context.read<Services>().formatterIfReady(
      widget.companyId,
    );
    final tokens = context.inTheme;
    final enabled = _editable && !_busy;
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_busy,
      child: Dialog(
        backgroundColor: tokens.surface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        shape: RoundedRectangleBorder(
          side: BorderSide(color: tokens.border),
          borderRadius: BorderRadius.circular(16),
        ),
        child: SizedBox(
          width: 640,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.reschedule
                            ? context.tr('planner_reschedule_title')
                            : widget.appointment == null
                            ? context.tr('planner_new')
                            : _editable
                            ? context.tr('planner_edit')
                            : context.tr('planner_appointment'),
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    if (enabled &&
                        !widget.reschedule &&
                        widget.appointment != null)
                      PopupMenuButton<PlannerAction>(
                        tooltip: context.tr('planner_actions'),
                        onSelected: (action) => Navigator.pop(context, action),
                        itemBuilder: (_) => plannerActions(
                          context,
                          widget.appointment!,
                          includeEdit: false,
                        ),
                      ),
                    IconButton(
                      tooltip: context.tr('close'),
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: SingleChildScrollView(
                    child: Theme(
                      data: theme.copyWith(
                        inputDecorationTheme: theme.inputDecorationTheme
                            .copyWith(
                              constraints: const BoxConstraints(minHeight: 44),
                            ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 6,
                        children: [
                          if (!widget.reschedule) ...[
                            if (_editable)
                              ClientPickerField(
                                companyId: widget.companyId,
                                selectedClientId: _clientId ?? '',
                                onSelected: _selectClient,
                                label: context.tr('client'),
                                enabled: enabled,
                              )
                            else
                              Text(widget.appointment!.clientName),
                            LabeledField(
                              label: context.tr('planner_description'),
                              child: TextField(
                                controller: _description,
                                readOnly: !enabled,
                                maxLines: 2,
                                minLines: 1,
                                maxLength: 1000,
                                decoration: InputDecoration(
                                  labelText: context.tr('planner_description'),
                                  counterText: '',
                                ),
                              ),
                            ),
                            if (_editable)
                              _choiceField(
                                context.tr('planner_assignee'),
                                widget.users,
                                _assignee,
                                (id) => setState(() => _assignee = id),
                                clearable: false,
                              ),
                            Divider(color: tokens.border),
                          ],
                          PlannerDateTimeFields(
                            militaryTime: widget.militaryTime,
                            start: _start,
                            end: _end,
                            formatter: formatter,
                            enabled: enabled,
                            onChanged: _setDateTime,
                          ),
                          if (_end.microsecondsSinceEpoch >
                              _start.microsecondsSinceEpoch)
                            Text(
                              context.tr('planner_duration', {
                                'value': formatDuration(
                                  Duration(
                                    microseconds:
                                        _end.microsecondsSinceEpoch -
                                        _start.microsecondsSinceEpoch,
                                  ),
                                  showSeconds: false,
                                ),
                              }),
                              style: theme.textTheme.bodySmall,
                            ),
                          if (!widget.reschedule)
                            LabeledField(
                              label: context.tr('planner_confirmation'),
                              child:
                                  DropdownButtonFormField<ConfirmationStatus>(
                                    initialValue: _confirmation,
                                    isExpanded: true,
                                    decoration: InputDecoration(
                                      labelText: context.tr(
                                        'planner_confirmation',
                                      ),
                                    ),
                                    items: [
                                      for (final status
                                          in ConfirmationStatus.values)
                                        DropdownMenuItem(
                                          value: status,
                                          child: Row(
                                            spacing: 8,
                                            children: [
                                              plannerConfirmationIcon(
                                                context,
                                                status,
                                              ),
                                              Expanded(
                                                child: Text(
                                                  context.tr(status.labelKey),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                    onChanged: enabled
                                        ? (status) => setState(
                                            () => _confirmation = status!,
                                          )
                                        : null,
                                  ),
                            ),
                          if (_activity != null)
                            FutureBuilder<List<PlannerActivity>>(
                              future: _activity,
                              builder: (context, snapshot) {
                                final events = snapshot.data;
                                if (events == null || events.isEmpty) {
                                  return const SizedBox.shrink();
                                }
                                final local = MaterialLocalizations.of(context);
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      context.tr('planner_activity'),
                                      style: theme.textTheme.titleSmall,
                                    ),
                                    for (final event in events)
                                      Builder(
                                        builder: (context) {
                                          final date = tz.TZDateTime.from(
                                            event.occurredAt,
                                            widget.zone,
                                          );
                                          final label = context.tr(
                                            'planner_activity_${event.type.split('.').last}',
                                          );
                                          final time = local.formatTimeOfDay(
                                            TimeOfDay.fromDateTime(date),
                                            alwaysUse24HourFormat:
                                                widget.militaryTime ??
                                                MediaQuery.alwaysUse24HourFormatOf(
                                                  context,
                                                ),
                                          );
                                          return Text(
                                            '$label · ${local.formatMediumDate(date)} $time',
                                          );
                                        },
                                      ),
                                  ],
                                );
                              },
                            ),
                          if (_options != null && _editable) _referenceFields(),
                        ],
                      ),
                    ),
                  ),
                ),
                Divider(color: tokens.border),
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(64, 44),
                      ),
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      child: Text(context.tr(_editable ? 'cancel' : 'close')),
                    ),
                    if (_editable)
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(64, 44),
                        ),
                        onPressed: _busy ? null : _save,
                        child: Text(
                          _busy
                              ? context.tr('planner_saving')
                              : context.tr('planner_save'),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _referenceFields() => FutureBuilder(
    future: _options,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(
            () => _options = widget.api.options(clientId: _clientId),
          ),
          child: Text(context.tr('planner_retry_references')),
        );
      }
      final data = snapshot.data!;
      final contacts = plannerChoices(
        data['client_contact_id'] ?? const <Object>[],
      );
      final fields = [
        for (final (key, label) in [
          ('project_id', context.tr('project')),
          ('quote_id', context.tr('quote')),
          ('task_id', context.tr('task')),
        ])
          _choiceField(
            label,
            plannerChoices(data[key]),
            _references[key],
            (id) => setState(() => _references[key] = id),
          ),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _choiceField(
            context.tr('contact'),
            contacts,
            _contactId ?? (contacts.length == 1 ? contacts.single.id : null),
            (id) => setState(() => _contactId = id),
            clearable: contacts.length != 1,
          ),
          ExpansionTile(
            dense: true,
            tilePadding: EdgeInsets.zero,
            title: Text(context.tr('planner_related')),
            children: fields,
          ),
        ],
      );
    },
  );
}

class PlannerDateTimeFields extends StatelessWidget {
  const PlannerDateTimeFields({
    super.key,
    required this.start,
    required this.end,
    required this.onChanged,
    this.formatter,
    this.enabled = true,
    this.militaryTime,
  });

  final DateTime start, end;
  final Formatter? formatter;
  final bool enabled;
  final bool? militaryTime;
  final void Function(DateTime, TimeOfDay, {required bool start}) onChanged;

  Widget _fields(
    BuildContext context,
    DateTime value,
    double width, {
    required bool start,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        SizedBox(
          width: width,
          child: InDateField(
            useThemeBorder: true,
            labelText: context.tr(
              start ? 'planner_start_date' : 'planner_end_date',
            ),
            value: DateTime(value.year, value.month, value.day),
            formatter: formatter,
            enabled: enabled,
            onChanged: (date) {
              if (date != null) {
                onChanged(date, TimeOfDay.fromDateTime(value), start: start);
              }
            },
          ),
        ),
        SizedBox(
          width: width,
          child: InTimeField(
            compact: false,
            militaryTime: militaryTime,
            labelText: context.tr(
              start ? 'planner_start_time' : 'planner_end_time',
            ),
            value: TimeOfDay.fromDateTime(value),
            formatter: formatter,
            enabled: enabled,
            onChanged: (time) {
              if (time != null) onChanged(value, time, start: start);
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final max = constraints.maxWidth;
      final width = max >= 350 ? (max - 8) / 2 : max;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          _fields(context, start, width, start: true),
          _fields(context, end, width, start: false),
        ],
      );
    },
  );
}
