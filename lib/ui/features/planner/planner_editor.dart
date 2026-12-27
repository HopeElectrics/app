import 'package:admin/app/services.dart';
import 'package:admin/data/models/domain/client.dart';
import 'package:admin/data/services/api_exception.dart';
import 'package:admin/l10n/localization.dart';
import 'package:admin/ui/core/widgets/client_picker_field.dart';
import 'package:admin/ui/core/widgets/in_date_field.dart';
import 'package:admin/ui/core/widgets/searchable_dropdown_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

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
    this.appointment,
  });

  final String companyId, currentUserId;
  final PlannerApi api;
  final List<PlannerChoice> users;
  final tz.Location zone;
  final DateTime initialStart;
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
    widget.appointment?.end ??
        widget.initialStart.add(const Duration(hours: 1)),
    widget.zone,
  );
  late var _confirmation =
      widget.appointment?.confirmation ?? ConfirmationStatus.notSent;
  late bool _completed = widget.appointment?.completed ?? false;
  Future<Map<String, dynamic>>? _options;
  bool _busy = false;
  String? _error;

  bool get _editable => widget.appointment?.canEdit ?? true;

  @override
  void initState() {
    super.initState();
    if (_clientId != null && _editable) {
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

  Future<void> _pickTime({required bool start}) async {
    final current = start ? _start : _end;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (mounted && time != null) _setDateTime(current, time, start: start);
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
        final duration = _end.difference(_start);
        _start = chosen;
        if (duration > Duration.zero) {
          _end = tz.TZDateTime.from(chosen.add(duration), widget.zone);
        }
      } else {
        _end = chosen;
      }
    });
  }

  Future<void> _save() async {
    if (_clientId == null ||
        _assignee == null ||
        _description.text.trim().isEmpty) {
      setState(
        () => _error = 'Select a customer and assigned user, and enter a work description.',
      );
      return;
    }
    if (!_end.isAfter(_start)) {
      setState(() => _error = 'The end must be after the start.');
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
        'completed': _completed,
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

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete appointment?'),
        content: const Text('This removes the appointment from the Planner.'),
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
      await _submit(() => widget.api.delete(_id));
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
    final local = MaterialLocalizations.of(context);
    final formatter = context.read<Services>().formatterIfReady(
      widget.companyId,
    );
    Widget dateTimeFields(
      String label,
      DateTime value, {
      required bool start,
    }) => Row(
      spacing: 8,
      children: [
        Expanded(
          child: InDateField(
            labelText: label,
            value: value,
            formatter: formatter,
            enabled: _editable && !_busy,
            onChanged: (date) {
              if (date != null) {
                _setDateTime(date, TimeOfDay.fromDateTime(value), start: start);
              }
            },
          ),
        ),
        OutlinedButton(
          onPressed: _editable && !_busy ? () => _pickTime(start: start) : null,
          child: Text(local.formatTimeOfDay(TimeOfDay.fromDateTime(value))),
        ),
      ],
    );
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(
          widget.appointment == null
              ? 'Schedule appointment'
              : _editable
              ? 'Edit appointment'
              : 'Appointment',
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (_editable) ...[
                  ClientPickerField(
                    companyId: widget.companyId,
                    selectedClientId: _clientId ?? '',
                    onSelected: _selectClient,
                  ),
                  _choiceField(
                    'Assigned user',
                    widget.users,
                    _assignee,
                    (id) => setState(() => _assignee = id),
                    clearable: false,
                  ),
                ] else ...[
                  Text(widget.appointment!.clientName),
                  Text(
                    widget.users
                            .where((user) => user.id == _assignee)
                            .firstOrNull
                            ?.label ??
                        '',
                  ),
                ],
                TextField(
                  controller: _description,
                  readOnly: !_editable || _busy,
                  minLines: 1,
                  maxLines: 3,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                    labelText: 'Work description',
                    counterText: '',
                  ),
                ),
                TextField(
                  controller: _address,
                  readOnly: !_editable || _busy,
                  minLines: 1,
                  maxLines: 2,
                  maxLength: 1000,
                  decoration: InputDecoration(
                    labelText: context.tr('address'),
                    counterText: '',
                  ),
                ),
                if (_options != null && _editable)
                  FutureBuilder(
                    future: _options,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const LinearProgressIndicator();
                      }
                      if (snapshot.hasError) {
                        return TextButton(
                          onPressed: () => setState(
                            () => _options = widget.api.options(
                              clientId: _clientId,
                            ),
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
                  ),
                dateTimeFields('Start date', _start, start: true),
                dateTimeFields('End date', _end, start: false),
                Text(
                  widget.zone.name,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                DropdownButtonFormField<ConfirmationStatus>(
                  initialValue: _confirmation,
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
                  onChanged: _editable && !_busy
                      ? (status) => setState(() => _confirmation = status!)
                      : null,
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.tr('completed')),
                  value: _completed,
                  onChanged: _editable && !_busy
                      ? (value) => setState(() => _completed = value ?? false)
                      : null,
                ),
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
        actions: [
          if (_editable && widget.appointment != null)
            TextButton(
              onPressed: _busy ? null : _delete,
              child: Text(context.tr('delete')),
            ),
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
    );
  }
}
