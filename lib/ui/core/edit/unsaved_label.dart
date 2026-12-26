import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:admin/app/design_tokens.dart';
import 'package:admin/app/services.dart';
import 'package:admin/l10n/localization.dart';
import 'package:admin/ui/core/edit/generic_edit_view_model.dart';
import 'package:admin/utils/formatting.dart';

/// "Unsaved" at an edit screen's title while the form holds changes the user
/// has not saved, and "Saved · 18:56" once an editor that stays open has
/// saved them (invoiceninja/app#272): beside the title on a wide header, under
/// it on a narrow one (a side pane, a phone), which has no room beside it.
///
/// A settings page has no "Saved" state: its save leaves the page clean, so the
/// word would only flash. "Unsaved" is a live region, so a screen reader hears
/// the form go dirty once rather than finding out at the discard prompt;
/// "Saved" is not, since the save's own toast says it.
///
/// Two drivers: an entity edit screen hands over its view model
/// ([UnsavedLabel.new]); a settings page, whose draft lives on a
/// `SettingsDraftHost` rather than a [GenericEditViewModel], hands over the
/// host as a plain [Listenable] plus a getter ([UnsavedLabel.listening]).
class UnsavedLabel extends StatelessWidget {
  /// Driven by an entity edit view model: dirty and not mid-save.
  UnsavedLabel({
    super.key,
    required GenericEditViewModel<Object?> vm,
    this.underTitle = false,
  }) : listenable = vm,
       isDirty = (() => vm.isDirty && !vm.isSaving),
       savedAt = (() =>
           vm.isSaving || vm.submitError != null ? null : vm.savedAt);

  /// Driven by any [Listenable] — [isDirty] is re-read on every notify.
  const UnsavedLabel.listening({
    super.key,
    required this.listenable,
    required this.isDirty,
  }) : savedAt = null,
       underTitle = false;

  final Listenable listenable;

  /// When the record was last saved here; read while not dirty.
  final DateTime? Function()? savedAt;

  /// Drawn on a line of its own under the title, not after it.
  final bool underTitle;

  /// True while the label should show. Fold "not saving" in here: the word
  /// must not sit beside a spinner.
  final bool Function() isDirty;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final dirty = isDirty();
        final saved = dirty ? null : savedAt?.call();
        if (!dirty && saved == null) return const SizedBox.shrink();
        final tokens = context.inTheme;
        // Text in the warning ink on the bar, not on `warningSoft`: that pair
        // measures 4.2:1 in the light themes, short of AA for text this small.
        final color = dirty ? tokens.warning : tokens.ink3;
        final label = Row(
          key: ValueKey(dirty ? 'unsaved-label' : 'saved-label'),
          mainAxisSize: MainAxisSize.min,
          children: [
            // Not under a title: its room can be less than the dot takes.
            if (dirty && !underTitle) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: InSpacing.xs),
            ],
            Flexible(
              child: Text(
                dirty
                    ? context.tr('unsaved')
                    : '${context.tr('saved')} · ${_time(context, saved!)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: underTitle ? 11 : 12,
                  height: underTitle ? 1.2 : null,
                  fontWeight: dirty ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        );
        return Padding(
          padding: EdgeInsetsDirectional.only(
            start: underTitle ? 0 : InSpacing.sm,
          ),
          child: dirty ? Semantics(liveRegion: true, child: label) : label,
        );
      },
    );
  }

  /// The clock time as the company writes times.
  static String _time(BuildContext context, DateTime at) {
    final services = context.read<Services?>();
    final companyId = services?.auth.session.value?.currentCompanyId;
    final formatter = companyId == null
        ? null
        : services?.formatterIfReady(companyId);
    return formatTimeOfDay(
      at.hour,
      at.minute,
      military: formatter?.settings.enableMilitaryTime ?? true,
    );
  }
}
