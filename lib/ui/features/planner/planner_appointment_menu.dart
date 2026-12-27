import 'package:material_ui/material_ui.dart';

import 'planner_data.dart';

List<PopupMenuEntry<PlannerAction>> plannerActions(
  PlannerAppointment appointment, {
  bool includeEdit = true,
}) => [
  if (includeEdit)
    const PopupMenuItem(
      value: PlannerAction.edit,
      child: Text('Edit appointment'),
    ),
  const PopupMenuItem(
    value: PlannerAction.reschedule,
    child: Text('Reschedule'),
  ),
  PopupMenuItem(
    value: PlannerAction.completion,
    child: Text(appointment.completed ? 'Reopen' : 'Mark as completed'),
  ),
  const PopupMenuItem(
    value: PlannerAction.delete,
    child: Text('Delete appointment'),
  ),
];
