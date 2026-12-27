import 'package:admin/app/design_tokens.dart';
import 'package:admin/app/services.dart';
import 'package:admin/data/models/domain/client.dart';
import 'package:admin/data/services/api_exception.dart';
import 'package:admin/l10n/localization.dart';
import 'package:admin/ui/core/widgets/client_picker_field.dart';
import 'package:admin/ui/core/widgets/in_date_field.dart';
import 'package:admin/ui/core/widgets/in_time_field.dart';
import 'package:admin/ui/core/widgets/searchable_dropdown_field.dart';
import 'package:admin/utils/formatting.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

import 'planner_appointment_menu.dart';
import 'planner_data.dart';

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
  });

  final String companyId, currentUserId;
  final PlannerApi api;
  final List<PlannerChoice> users;
  final tz.Location zone;
  final DateTime initialStart, initialEnd;
  final bool reschedule;
  final PlannerAppointment? appointment;

  @override
  State<PlannerEditor> createState() => _PlannerEditorState();
}

class _PlannerEditorState extends State<PlannerEditor> {
  late final _id = widget.appointment?.id ?? const Uuid().v4();
  late final _description = TextEditingController(
    text: widget.appointment?.description,
  );
  late final _address = TextEditingController(
    text: widget.appointment?.address,
  );
  late String? _clientId = widget.appointment?.clientId;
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
  bool _busy = false;
  String? _error;

  bool get _editable => widget.appointment?.canEdit ?? true;

  @override
  void initState() {
    super.initState();
    if (_clientId != null && _editable && !widget.reschedule) {
      _options = widget.api.options(clientId: _clientId);
    }
  }

  @override
  void dispose() {
    _description.dispose();
    _address.dispose();
    super.dispose();
  }

  void _selectClient(Client? client) {
    if (_busy || client?.id == _clientId) return;
    setState(() {
      _clientId = client?.id;
      if (client != null) {
        final country = context.read<Services>().statics.country(
          client.countryId,
        );
        _address.text = [
          client.address1,
          client.address2,
          client.city,
          client.state,
          client.postalCode,
          country?.name ?? '',
        ].where((part) => part.trim().isNotEmpty).join(', ');
      } else {
        _address.clear();
      }
      _references.updateAll((_, _) => null);
      _options = _clientId == null
          ? null
          : widget.api.options(clientId: _clientId);
    });
  }

  void _setDateTime(DateTime date, TimeOfDay time, {required bool start}) {
    final chosen = tz.TZDateTime(
      widget.zone,
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    if (chosen.hour != time.hour || chosen.minute != time.minute) {
      setState(() => _error = 'That time is skipped when the clocks change.');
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
      setState(
        () => _error = 'Select a customer and assigned user, and enter a work description.',
      );
      return;
    }
    if (!_end.isAfter(_start)) {
      setState(() => _error = 'The end must be after the start.');
      return;
    }
    if (widget.reschedule) {
      await _submit(
        () => widget.api.reschedule(_id, (start: _start, end: _end)),
      );
      return;
    }
    await _submit(
      () => widget.api.save(_id, {
        'client_id': _clientId,
        'assigned_user_id': _assignee,
        ..._references,
        'description': _description.text.trim(),
        'address': _address.text.trim(),
        'starts_at': _start.toUtc().toIso8601String(),
        'ends_at': _end.toUtc().toIso8601String(),
        'confirmation_status': _confirmation.code,
        if (widget.appointment == null) 'completed': false,
      }, create: widget.appointment == null),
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
            : 'Could not update the Planner. Please try again.';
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
    return PopScope(
      canPop: !_busy,
      child: Dialog(
        backgroundColor: tokens.surface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        child: SizedBox(
          width: 520,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.reschedule
                            ? 'Reschedule appointment'
                            : widget.appointment == null
                            ? 'New appointment'
                            : _editable
                            ? 'Edit appointment'
                            : 'Appointment',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    if (enabled &&
                        !widget.reschedule &&
                        widget.appointment != null)
                      PopupMenuButton<PlannerAction>(
                        tooltip: 'Appointment actions',
                        onSelected: (action) => Navigator.pop(context, action),
                        itemBuilder: (_) => plannerActions(
                          widget.appointment!,
                          includeEdit: false,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        PlannerDateTimeFields(
                          start: _start,
                          end: _end,
                          formatter: formatter,
                          enabled: enabled,
                          onChanged: _setDateTime,
                        ),
                        Text(
                          widget.zone.name,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (!widget.reschedule) ...[
                          if (_editable) ...[
                            ClientPickerField(
                              companyId: widget.companyId,
                              selectedClientId: _clientId ?? '',
                              onSelected: _selectClient,
                              enabled: enabled,
                            ),
                            _choiceField(
                              'Assigned user',
                              widget.users,
                              _assignee,
                              (id) => setState(() => _assignee = id),
                              clearable: false,
                            ),
                          ] else
                            Text(widget.appointment!.clientName),
                          TextField(
                            controller: _description,
                            readOnly: !enabled,
                            maxLines: 2,
                            minLines: 1,
                            maxLength: 1000,
                            decoration: const InputDecoration(
                              labelText: 'Work description',
                              counterText: '',
                            ),
                          ),
                          TextField(
                            controller: _address,
                            readOnly: !enabled,
                            maxLength: 1000,
                            decoration: InputDecoration(
                              labelText: context.tr('address'),
                              counterText: '',
                            ),
                          ),
                          if (_options != null && _editable) _referenceFields(),
                          DropdownButtonFormField<ConfirmationStatus>(
                            initialValue: _confirmation,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Customer confirmation',
                            ),
                            items: [
                              for (final status in ConfirmationStatus.values)
                                DropdownMenuItem(
                                  value: status,
                                  child: Text(status.label),
                                ),
                            ],
                            onChanged: enabled
                                ? (status) =>
                                      setState(() => _confirmation = status!)
                                : null,
                          ),
                        ],
                        if (_error != null)
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      child: Text(context.tr(_editable ? 'cancel' : 'close')),
                    ),
                    if (_editable)
                      FilledButton(
                        onPressed: _busy ? null : _save,
                        child: Text(context.tr('save')),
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
          child: const Text('Retry loading references'),
        );
      }
      final data = snapshot.data!;
      return Column(
        spacing: 8,
        children: [
          for (final (key, label) in [
            ('project_id', context.tr('project')),
            ('quote_id', context.tr('quote')),
            ('task_id', context.tr('task')),
          ])
            if ((data[key] as List).isNotEmpty)
              _choiceField(
                label,
                plannerChoices(data[key]),
                _references[key],
                (id) => setState(() => _references[key] = id),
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
  });

  final DateTime start, end;
  final Formatter? formatter;
  final bool enabled;
  final void Function(DateTime, TimeOfDay, {required bool start}) onChanged;

  Widget _fields(DateTime value, double width, {required bool start}) {
    final label = start ? 'Start' : 'End';
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        SizedBox(
          width: width,
          child: InDateField(
            labelText: '$label date',
            value: value,
            formatter: formatter,
            enabled: enabled,
            onChanged: (date) {
              if (date != null)
                onChanged(date, TimeOfDay.fromDateTime(value), start: start);
            },
          ),
        ),
        SizedBox(
          width: width,
          child: InTimeField(
            labelText: '$label time',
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
          _fields(start, width, start: true),
          _fields(end, width, start: false),
        ],
      );
    },
  );
}
