import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import 'package:admin/app/services.dart';
import 'package:admin/data/models/domain/task.dart';
import 'package:admin/domain/entity_type.dart';
import 'package:admin/l10n/localization.dart';
import 'package:admin/ui/core/widgets/notify.dart';
import 'package:admin/ui/core/widgets/toast_controller.dart';

/// Once [task] is finished, and no task of its project is left open, offers to
/// archive the project (invoiceninja/app#264): a project has no "done" of its
/// own, and archiving is how one is finished. An offer in a toast, never a
/// question, since more tasks may well be on their way.
///
/// Finished is archived, or in the last status of the board. Said only when
/// proven: the project's tasks are asked for from the server first, so one this
/// device never loaded still counts as open, and offline nothing is offered.
Future<void> offerToArchiveFinishedProject(
  BuildContext context, {
  required String companyId,
  required Task task,
}) async {
  final projectId = task.projectId;
  if (projectId.isEmpty || projectId.startsWith('tmp_')) return;
  final services = context.read<Services>();
  final toasts = Notify.capture(context);
  final l10n = Localization.of(context);
  if (toasts == null || l10n == null) return;
  try {
    final statuses = await services.taskStatuses
        .watchAll(companyId: companyId)
        .first;
    final lastStatusId = statuses.length < 2 ? null : statuses.last.id;
    // The change itself first: most tasks are not the last, and this one may
    // have moved to a status that finishes nothing.
    final now = await services.tasks
        .watch(companyId: companyId, id: task.id)
        .first;
    if (now != null && !_isFinished(now, lastStatusId)) return;
    // Usually answered here, by another open task already on the device.
    final known = await services.tasks
        .watchPage(companyId: companyId, projectId: projectId)
        .first;
    if (known.any((t) => !_isFinished(t, lastStatusId))) return;
    if (await _hasOpenTask(services, companyId, projectId, lastStatusId)) {
      return;
    }
    final project = await services.projects
        .watch(companyId: companyId, id: projectId)
        .first;
    if (project == null || project.archivedAt != null || project.isDeleted) {
      return;
    }
    final session = services.auth.session.value;
    if (session == null ||
        session.currentCompanyId != companyId ||
        !session.canEditRecord(
          'project',
          createdBy: project.userId,
          assignedTo: project.assignedUserId,
          recordId: project.id,
        ) ||
        !(session.currentCompany?.moduleEnabled(EntityType.project) ?? false)) {
      return;
    }
    toasts.show(
      variant: NotifyVariant.info,
      message: l10n.lookup('project_has_no_open_tasks', {
        'project': project.name,
      }),
      atLeast: const Duration(seconds: 8),
      action: NotifyAction(l10n.lookup('archive_project'), () async {
        try {
          await services.projects.archive(companyId: companyId, id: projectId);
          toasts.success(
            l10n.lookup('archived_project'),
            action: NotifyAction(
              l10n.lookup('undo'),
              undo: true,
              () => unawaited(
                services.projects.restore(companyId: companyId, id: projectId),
              ),
            ),
          );
        } catch (_) {
          toasts.error(l10n.lookup('could_not_save'));
        }
      }),
    );
  } catch (_) {
    // Offline, or the server refused: an offer is not worth an error.
  }
}

bool _isFinished(Task task, String? lastStatusId) =>
    task.archivedAt != null ||
    task.isDeleted ||
    (task.statusId == lastStatusId && !task.isRunning);

/// Pages read before giving up on the proof: a project with more tasks than
/// this still active is not one anybody finishes by its last card.
const int _kMaxPages = 4;

Future<bool> _hasOpenTask(
  Services services,
  String companyId,
  String projectId,
  String? lastStatusId,
) async {
  for (var page = 1; page <= _kMaxPages; page++) {
    final hasMore = await services.tasks.ensurePageLoaded(
      companyId: companyId,
      page: page,
      extraFilters: {
        'project_tasks': {projectId},
      },
    );
    final loaded = await services.tasks
        .watchPage(
          companyId: companyId,
          projectId: projectId,
          loadedPages: page,
        )
        .first;
    if (loaded.any((t) => !_isFinished(t, lastStatusId))) return true;
    if (!hasMore) return false;
  }
  return true;
}
