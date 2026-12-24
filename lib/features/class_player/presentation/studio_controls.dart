import 'package:flutter/material.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'controls.dart';

class StudioHeader extends StatelessWidget {
  const StudioHeader(
    this.p, {
    super.key,
    required this.section,
    required this.browse,
  });
  final RidePlayer p;
  final PlaylistKind? section;
  final ValueChanged<PlaylistKind> browse;

  @override
  Widget build(BuildContext context) {
    final accent = sectionColor(p.kind, p.preferences);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [sections(accent), clocks(accent)],
    );
  }

  Widget sections(Color accent) {
    final selected = section ?? p.kind;
    return Row(
      children: [
        for (final kind in PlaylistKind.values)
          if (p.first(kind) >= 0)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    minimumSize: const Size(36, 40),
                    backgroundColor: selected == kind
                        ? sectionColor(
                            kind,
                            p.preferences,
                          ).withValues(alpha: 0.15)
                        : panel,
                    foregroundColor: selected == kind
                        ? sectionColor(kind, p.preferences)
                        : muted,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  onPressed: () => browse(kind),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (p.kind == kind) ...[
                          Icon(
                            Icons.graphic_eq_rounded,
                            color: accent,
                            size: 16,
                            semanticLabel: 'Live section',
                          ),
                          const SizedBox(width: 3),
                        ],
                        Text(kind.label),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Widget clocks(Color accent) => ListenableBuilder(
    listenable: p,
    builder: (context, _) {
      final issue = p.silent || p.error != null
          ? null
          : trackProblem(p.entry, p.music);
      final estimate = TimeOfDay.fromDateTime(
        DateTime.now().add(p.remaining),
      ).format(context);
      final indefinite =
          p.waiting ||
          p.boundary == Boundary.repeat ||
          (p.kind == PlaylistKind.pre &&
              !p.preferences.get(Pref.startWorkout)) ||
          (!p.preferences.get(Pref.advance) && p.following != null);
      final style = digits.copyWith(fontSize: 12, color: muted);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (p.silent)
              Text(
                'SILENT REHEARSAL',
                style: accentLabel.copyWith(color: accent),
              ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 2,
              children: [
                Text(
                  'Workout ${durationToMMSS(p.workoutElapsed)}',
                  style: style.copyWith(color: accent),
                ),
                Text('${durationToMMSS(p.remaining)} left', style: style),
                Text(
                  p.finished
                      ? 'Finished'
                      : indefinite
                      ? 'Manual start'
                      : 'Est. $estimate',
                  style: style,
                ),
              ],
            ),
            if (issue != null)
              Text(issue, style: const TextStyle(color: Colors.amber)),
          ],
        ),
      );
    },
  );
}

class StudioFooter extends StatelessWidget {
  const StudioFooter(
    this.p, {
    super.key,
    required this.away,
    required this.checking,
    required this.backToLive,
  });
  final RidePlayer p;
  final bool away, checking;
  final VoidCallback backToLive;
  @override
  Widget build(BuildContext context) {
    final accent = sectionColor(p.kind, p.preferences);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (away) returnButton(accent) else const Divider(height: 1),
        AbsorbPointer(
          absorbing: checking,
          child: ListenableBuilder(
            listenable: p,
            builder: (_, _) => Transport(p, key: ValueKey(p.index)),
          ),
        ),
        startButton(),
      ],
    );
  }

  Widget startButton() {
    final target = p.nextSection;
    if (target == null || p.finished) return const SizedBox.shrink();
    final color = sectionColor(target, p.preferences);
    final label = target == PlaylistKind.workout
        ? 'Start Class'
        : 'Start Cooldown';
    final fade = p.preferences.get(Pref.fade);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: color,
            foregroundColor: ink,
            minimumSize: const Size(46, 42),
          ),
          onPressed: p.locked || p.busy
              ? null
              : () {
                  backToLive();
                  p.startSection(target);
                },
          icon: const Icon(Icons.skip_next_rounded),
          label: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(p.transition == null ? label : 'Starting ${target.label}…'),
              if (p.playing && p.transition == null && fade > 0)
                Text(
                  p.canFade ? '  ·  ${fade}s fade' : '  ·  Direct',
                  style: const TextStyle(fontSize: 12),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget returnButton(Color accent) => OutlinedButton(
    onPressed: backToLive,
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      foregroundColor: accent,
      backgroundColor: accent.withValues(alpha: .08),
      side: BorderSide(color: accent.withValues(alpha: .55)),
    ),
    child: Row(
      children: [
        const Icon(Icons.vertical_align_top_rounded, size: 18),
        const SizedBox(width: 6),
        const Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Back to Live'),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            p.cues.current?.title ?? p.entry.displayTitle,
            textAlign: TextAlign.end,
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
            style: const TextStyle(fontSize: 12, color: muted),
          ),
        ),
      ],
    ),
  );
}
