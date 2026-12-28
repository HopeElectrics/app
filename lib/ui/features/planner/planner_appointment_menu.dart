import 'package:admin/app/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

import 'package:admin/ui/features/planner/planner_data.dart';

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

Color plannerStatusColor(BuildContext context, ConfirmationStatus status) {
  final tokens = context.inTheme;
  return switch (status) {
    ConfirmationStatus.notSent => tokens.draft,
    ConfirmationStatus.awaiting => tokens.sent,
    ConfirmationStatus.confirmed =>
      Theme.of(context).brightness == Brightness.dark
          ? Colors.lightBlueAccent
          : Colors.blue.shade800,
    ConfirmationStatus.declined => tokens.overdue,
  };
}
