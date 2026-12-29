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

Color plannerBarColor(BuildContext context, ConfirmationStatus status) {
  final tokens = context.inTheme;
  return switch (status) {
    ConfirmationStatus.notSent => tokens.draft,
    ConfirmationStatus.awaiting => tokens.sent,
    ConfirmationStatus.confirmed =>
      Theme.of(context).brightness == Brightness.dark
          ? Colors.lightBlueAccent
          : Colors.blue.shade800,
    ConfirmationStatus.declined => tokens.overdue,
    ConfirmationStatus.reschedulingRequested => tokens.sent,
  };
}

Widget plannerConfirmationIcon(
  BuildContext context,
  ConfirmationStatus status, {
  double size = 14,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  final (icon, color) = switch (status) {
    ConfirmationStatus.notSent => (
      Icons.circle_outlined,
      dark ? Colors.grey.shade300 : Colors.grey.shade700,
    ),
    ConfirmationStatus.awaiting => (
      Icons.schedule,
      dark ? Colors.orange.shade300 : Colors.orange.shade900,
    ),
    ConfirmationStatus.confirmed => (
      Icons.check_circle_outline,
      dark ? Colors.green.shade300 : Colors.green.shade800,
    ),
    ConfirmationStatus.declined => (
      Icons.cancel_outlined,
      dark ? Colors.red.shade300 : Colors.red.shade800,
    ),
    ConfirmationStatus.reschedulingRequested => (
      Icons.event_repeat,
      dark ? Colors.purple.shade200 : Colors.purple.shade800,
    ),
  };
  return Icon(
    icon,
    size: size,
    color: color,
    semanticLabel: context.tr(status.labelKey),
  );
}
