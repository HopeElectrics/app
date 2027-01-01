import 'package:admin/data/services/api_client.dart';
import 'package:uuid/uuid.dart';

enum PlannerView { daily, weekly, monthly }

enum ConfirmationStatus {
  notSent('not_sent', 'planner_not_sent'),
  awaiting('awaiting', 'planner_awaiting'),
  confirmed('confirmed', 'planner_confirmed'),
  declined('declined', 'planner_declined'),
  reschedulingRequested(
    'reschedule_requested',
    'planner_rescheduling_requested',
  );

  const ConfirmationStatus(this.code, this.labelKey);
  final String code;
  final String labelKey;
}

typedef PlannerInterval = ({DateTime start, DateTime end});

enum PlannerAction { edit, reschedule, completion, delete }

class PlannerAppointment {
  PlannerAppointment(Map<String, dynamic> data)
    : id = data['id'] as String,
      clientId = data['client_id'] as String?,
      clientContactId = data['client_contact_id'] as String?,
      clientName = data['client_name'] as String,
      assignedUserId = data['assigned_user_id'] as String?,
      projectId = data['project_id'] as String?,
      quoteId = data['quote_id'] as String?,
      taskId = data['task_id'] as String?,
      description = data['description'] as String,
      address = data['address'] as String?,
      start = DateTime.parse(data['starts_at'] as String),
      end = DateTime.parse(data['ends_at'] as String),
      confirmation = ConfirmationStatus.values.firstWhere(
        (status) => status.code == data['confirmation_status'],
      ),
      completed = data['completed'] as bool,
      canEdit = data['can_edit'] as bool;

  final String id;
  final String? clientId,
      clientContactId,
      assignedUserId,
      projectId,
      quoteId,
      taskId,
      address;
  final String clientName, description;
  final DateTime start, end;
  final ConfirmationStatus confirmation;
  final bool completed, canEdit;
}

typedef PlannerChoice = ({String id, String label});

List<PlannerChoice> plannerChoices(dynamic value) => (value as List<dynamic>)
    .map((item) => (id: item['id'] as String, label: item['label'] as String))
    .toList();

typedef PlannerActivity = ({String type, DateTime occurredAt});

class PlannerCalendar {
  PlannerCalendar(Map<String, dynamic> data)
    : editing = data['editing'] == true,
      canUnlock = data['can_unlock'] == true,
      canRecover = data['can_recover'] == true,
      editingOwner = data['editing_owner'] as String?,
      publishPreview = data['publish_preview'] as String?,
      recoverySession = data['recovery_session'] as String?,
      publishedActivity = (data['published_activity'] as num?)?.toInt() ?? 0,
      changes = (data['changes'] as Map<String, dynamic>?) ?? const {};

  final bool editing;
  final bool canUnlock;
  final bool canRecover;
  final String? editingOwner, publishPreview, recoverySession;
  final int publishedActivity;
  final Map<String, dynamic> changes;

  int count(String key) => (changes[key] as num?)?.toInt() ?? 0;
  int get unpublished =>
      count('created') + count('updated') + count('cancelled');
}

class PlannerApi {
  const PlannerApi(this.client, this.isCurrentCompany);

  static const _path = '/api/v1/planner/appointments';
  static const _calendar = '/api/v1/planner/calendar';
  final ApiClient client;
  final bool Function() isCurrentCompany;

  void _checkCompany() {
    if (!isCurrentCompany()) throw StateError('The active company changed.');
  }

  Future<PlannerCalendar> calendar() async {
    _checkCompany();
    final result = await client.getOneWithQuery(_calendar, query: {});
    _checkCompany();
    return PlannerCalendar(result['data'] as Map<String, dynamic>);
  }

  Future<void> unlock() async {
    _checkCompany();
    await client.postJson('$_calendar/unlock', body: {});
    _checkCompany();
  }

  Future<void> publish(
    String preview, {
    bool keepPublishedResponses = false,
  }) async {
    _checkCompany();
    await client.postJson(
      '$_calendar/publish',
      body: {
        'preview': preview,
        if (keepPublishedResponses) 'keep_published_responses': true,
      },
    );
    _checkCompany();
  }

  Future<void> recover(String session) async {
    _checkCompany();
    await client.postJson('$_calendar/recover', body: {'session': session});
    _checkCompany();
  }

  Future<List<PlannerActivity>> activity(String appointmentId) async {
    _checkCompany();
    final result = await client.getOneWithQuery(
      '$_path/$appointmentId/activity',
      query: {},
    );
    _checkCompany();
    return (result['data'] as List<dynamic>)
        .map(
          (entry) => (
            type: entry['type'] as String,
            occurredAt: DateTime.parse(entry['occurred_at'] as String),
          ),
        )
        .toList();
  }

  Future<Map<String, dynamic>> options({String? clientId}) async {
    _checkCompany();
    final result = await client.getOneWithQuery(
      '$_path/options',
      query: {if (clientId != null) 'client_id': clientId},
    );
    _checkCompany();
    return result['data'] as Map<String, dynamic>;
  }

  Future<List<PlannerAppointment>> appointments(
    DateTime from,
    DateTime to,
  ) async {
    _checkCompany();
    final result = await client.getOneWithQuery(
      _path,
      query: {
        'from': from.toUtc().toIso8601String(),
        'to': to.toUtc().toIso8601String(),
      },
    );
    _checkCompany();
    return (result['data'] as List<dynamic>)
        .map((row) => PlannerAppointment(row as Map<String, dynamic>))
        .toList();
  }

  Future<void> save(
    String id,
    Map<String, dynamic> body, {
    required bool create,
  }) async {
    _checkCompany();
    if (create) {
      await client.postJson(_path, body: {'id': id, ...body});
    } else {
      await client.mutate(
        method: 'PUT',
        path: '$_path/$id',
        idempotencyKey: const Uuid().v4(),
        body: body,
      );
    }
    _checkCompany();
  }

  Future<void> reschedule(String id, PlannerInterval interval) => _update(id, {
    'starts_at': interval.start.toUtc().toIso8601String(),
    'ends_at': interval.end.toUtc().toIso8601String(),
  });

  Future<void> setCompleted(String id, bool completed) =>
      _update(id, {'completed': completed});

  Future<void> _update(String id, Map<String, dynamic> body) async {
    _checkCompany();
    await client.mutate(
      method: 'PATCH',
      path: '$_path/$id',
      idempotencyKey: const Uuid().v4(),
      body: body,
    );
    _checkCompany();
  }

  Future<void> delete(String id) async {
    _checkCompany();
    await client.mutate(
      method: 'DELETE',
      path: '$_path/$id',
      idempotencyKey: const Uuid().v4(),
    );
    _checkCompany();
  }
}
