import 'package:flutter/material.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';

/// The section title and totals remain visible when the list is collapsed.
class ClassSectionHeader extends StatelessWidget {
  const ClassSectionHeader({
    super.key,
    required this.kind,
    required this.accent,
    required this.items,
    required this.open,
    required this.shuffled,
    required this.hasIssue,
    required this.selecting,
    required this.onToggle,
    required this.onAdd,
    required this.onClear,
  });

  final PlaylistKind kind;
  final Color accent;
  final List<Entry> items;
  final bool open, shuffled, hasIssue, selecting;
  final ValueChanged<double> onToggle;
  final VoidCallback onAdd, onClear;

  @override
  Widget build(BuildContext context) {
    final cues = items.fold<int>(0, (sum, e) => sum + e.cues.length);
    final summary = Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 0, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                AnimatedRotation(
                  duration: AppMotion.duration(context, AppMotion.control),
                  turns: open ? .5 : 0,
                  child: Icon(Icons.expand_more, color: open ? accent : muted),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    kind.title,
                    style: heading.copyWith(fontSize: 20, color: accent),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: DefaultTextStyle(
              style: Theme.of(
                context,
              ).textTheme.bodyMedium!.copyWith(color: muted),
              child: Wrap(
                spacing: 12,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    durationToMMSS(Ride.totalTime(items)),
                    style: digits.copyWith(color: aqua),
                  ),
                  Text(songCount(items.length)),
                  Text(cueCount(cues)),
                  if (shuffled)
                    const Icon(
                      Icons.shuffle_rounded,
                      size: 16,
                      color: muted,
                      semanticLabel: 'Shuffle on',
                    ),
                  if (hasIssue)
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 17,
                      color: Colors.amber,
                      semanticLabel: 'Song needs attention',
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filled(
          tooltip: 'Add song to ${kind.title}',
          style: IconButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: ink,
          ),
          onPressed: onAdd,
          icon: const Icon(Icons.add),
        ),
        IconButton(
          tooltip: 'Clear all songs in ${kind.title}',
          onPressed: items.isEmpty ? null : onClear,
          icon: const Icon(Icons.delete_sweep_outlined),
          color: stopRed,
        ),
      ],
    );
    return SliverLayoutBuilder(
      builder: (context, constraints) => PinnedHeaderSliver(
        child: ColoredBox(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Material(
            key: ValueKey('header-${kind.name}'),
            color: panel,
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(20),
              bottom: Radius.circular(open ? 0 : 20),
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    expanded: open,
                    child: InkWell(
                      onTap: () => onToggle(constraints.scrollOffset),
                      child: summary,
                    ),
                  ),
                ),
                if (!selecting)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 6),
                    child: actions,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
