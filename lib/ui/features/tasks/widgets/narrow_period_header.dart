import 'package:material_ui/material_ui.dart';

import 'package:admin/app/design_tokens.dart';
import 'package:admin/l10n/localization.dart';

/// The Daily and Weekly views' header on a narrow pane, in two lines: the
/// chevrons, the day or week in view and Today; under them the totals and the
/// view's own buttons.
///
/// They shared one line, where the buttons took 304 px of a phone and the date
/// was the only child that could give way: "12/2…" at 411 px, and nothing at
/// all at 360. On its own line it is whole at the default text size, and
/// scales down rather than losing its end past that.
class NarrowPeriodHeader extends StatelessWidget {
  const NarrowPeriodHeader({
    super.key,
    required this.label,
    required this.summary,
    required this.onPrevious,
    required this.onNext,
    required this.onToday,
    required this.actions,
  });

  /// The day or the week in view.
  final String label;

  /// The totals under it; empty shows none.
  final String summary;

  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToday;

  /// The view's icon buttons, at the end of the second line.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final tokens = context.inTheme;
    return Container(
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(bottom: BorderSide(color: tokens.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: context.tr('previous'),
                icon: const Icon(Icons.chevron_left),
                onPressed: onPrevious,
              ),
              IconButton(
                tooltip: context.tr('next'),
                icon: const Icon(Icons.chevron_right),
                onPressed: onNext,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.titleMedium,
                    maxLines: 1,
                  ),
                ),
              ),
              IconButton(
                tooltip: context.tr('today'),
                icon: const Icon(Icons.today_outlined),
                onPressed: onToday,
              ),
            ],
          ),
          Row(
            children: [
              // In line with the chevron's glyph above.
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  summary,
                  style: TextStyle(fontSize: 12, color: tokens.ink3),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              ...actions,
            ],
          ),
        ],
      ),
    );
  }
}

/// Log Time as an icon, among [NarrowPeriodHeader.actions].
///
/// It names both of its colours. A filled icon button's own icon colour gives
/// way to the ambient `IconTheme`, and under `LegacyMaterialTheme`, which is
/// over every route, that is the framework's black or white: on the tonal
/// fill, which falls back to `ink`, the plus was black on black in the light
/// themes and white on white in the dark ones.
class LogTimeIconButton extends StatelessWidget {
  const LogTimeIconButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = context.inTheme;
    return IconButton.filledTonal(
      tooltip: context.tr('log_time'),
      style: IconButton.styleFrom(
        backgroundColor: tokens.accentSoft,
        foregroundColor: tokens.accentInk,
      ),
      onPressed: onPressed,
      icon: const Icon(Icons.add),
    );
  }
}
