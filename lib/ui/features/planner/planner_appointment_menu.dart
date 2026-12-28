import 'package:admin/l10n/localization.dart';
import 'package:admin/app/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

import 'package:admin/ui/features/planner/planner_data.dart';

List<PopupMenuEntry<PlannerAction>> plannerActions(
  BuildContext context,
  PlannerAppointment appointment, {
  bool includeEdit = true,
}) => [
  if (includeEdit)
    PopupMenuItem(
      value: PlannerAction.edit,
      child: Text(context.tr('planner_edit')),
    ),
  PopupMenuItem(
    value: PlannerAction.reschedule,
    child: Text(context.tr('planner_reschedule')),
  ),
  PopupMenuItem(
    value: PlannerAction.completion,
    child: Text(
      appointment.completed
          ? context.tr('planner_reopen')
          : context.tr('planner_complete'),
    ),
  ),
  PopupMenuItem(
    value: PlannerAction.delete,
    child: Text(context.tr('planner_delete')),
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
