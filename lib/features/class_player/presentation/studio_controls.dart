import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'controls.dart';
import 'queue_browser.dart';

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
      children: [sections(context, accent), clocks(accent)],
    );
  }

  Widget sections(BuildContext context, Color accent) {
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
                        MotionSize(
                          alignment: Alignment.centerLeft,
                          child: p.kind == kind
                              ? Padding(
                                  padding: const EdgeInsets.only(right: 3),
                                  child: Icon(
                                    Icons.graphic_eq_rounded,
                                    color: accent,
                                    size: 16,
                                    semanticLabel: 'Live section',
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),
                        AnimatedDefaultTextStyle(
                          duration: AppMotion.duration(
                            context,
                            AppMotion.expand,
                          ),
                          curve: AppMotion.ease,
                          style: Theme.of(context).textTheme.labelLarge!
                              .copyWith(
                                color: selected == kind
                                    ? sectionColor(kind, p.preferences)
                                    : muted,
                              ),
                          child: Text(kind.label),
                        ),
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
      final left = p.sectionRemaining;
      final rounded = Duration(
        seconds: (left.inMicroseconds / Duration.microsecondsPerSecond).ceil(),
      );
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
            Row(
              children: [
                Expanded(
                  child: _Clock(
                    '${p.kind.label} elapsed',
                    durationToMMSS(p.sectionElapsed),
                    color: accent,
                  ),
                ),
                Expanded(child: _Clock('Time left', durationToMMSS(rounded))),
                Expanded(child: _WorkoutEnd(p)),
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

class _Clock extends StatelessWidget {
  const _Clock(this.label, this.value, {this.color = Colors.white});
  final String label, value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          style: const TextStyle(fontSize: 11, color: muted),
        ),
      ),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          value,
          maxLines: 1,
          style: digits.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ),
    ],
  );
}

/// Playback samples refresh the estimate while playing. When paused, wake
/// just as the projected minute changes, without restarting the player.
class _WorkoutEnd extends StatefulWidget {
  const _WorkoutEnd(this.player);
  final RidePlayer player;

  @override
  State<_WorkoutEnd> createState() => _WorkoutEndState();
}

class _WorkoutEndState extends State<_WorkoutEnd> {
  Timer? refresh;
  DateTime? end;

  @override
  void initState() {
    super.initState();
    update();
  }

  @override
  void didUpdateWidget(_WorkoutEnd oldWidget) {
    super.didUpdateWidget(oldWidget);
    update();
  }

  void update() {
    refresh?.cancel();
    final p = widget.player;
    final time = end = p.workoutEnd;
    if (time == null || p.playing || p.workoutEnded) return;
    final delay =
        const Duration(minutes: 1) -
        Duration(
          seconds: time.second,
          milliseconds: time.millisecond,
          microseconds: time.microsecond,
        );
    refresh = Timer(delay, () => setState(update));
  }

  @override
  void dispose() {
    refresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Clock(
    widget.player.workoutEnded ? 'Workout ended' : 'Workout ends',
    end == null ? '—' : TimeOfDay.fromDateTime(end!).format(context),
  );
}

class StudioFooter extends StatelessWidget {
  const StudioFooter(
    this.p, {
    super.key,
    required this.away,
    required this.checking,
    required this.backToLive,
    required this.actions,
    required this.behind,
    required this.showDetails,
    required this.expanded,
    required this.browsingSection,
  });
  final RidePlayer p;
  final bool away, checking;
  final VoidCallback backToLive;
  final TrackActions actions;
  final bool behind, showDetails, expanded, browsingSection;
  @override
  Widget build(BuildContext context) {
    final accent = sectionColor(p.kind, p.preferences);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(height: 1),
        _currentTrack(context, accent),
        AbsorbPointer(
          absorbing: checking,
          child: ListenableBuilder(
            listenable: p,
            builder: (_, _) =>
                Transport(p, key: ValueKey(p.index), review: actions.review),
          ),
        ),
        MotionReveal(open: p.showWorkoutStart, child: startButton()),
      ],
    );
  }

  Widget startButton() {
    final color = sectionColor(PlaylistKind.workout, p.preferences);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: color,
            foregroundColor: ink,
            disabledBackgroundColor: Colors.white12,
            disabledForegroundColor: Colors.white54,
            minimumSize: const Size(46, 42),
          ),
          onPressed: p.canStartWorkout && !checking
              ? () {
                  backToLive();
                  p.startWorkout();
                }
              : null,
          icon: const Icon(Icons.skip_next_rounded),
          label: MotionSwap(
            p.startingWorkout,
            child: Text(
              p.startingWorkout ? 'Starting Workout…' : 'Start Workout',
            ),
          ),
        ),
      ),
    );
  }

  Widget _currentTrack(BuildContext context, Color accent) {
    final index = p.index;
    final entry = p.entry;
    final editable = actions.edit != null && !browsingSection;
    final canToggle = showDetails && !browsingSection;
    final duration = AppMotion.duration(context, AppMotion.expand);
    return Padding(
      key: const ValueKey('current-song'),
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              expanded: canToggle ? expanded : null,
              child: InkWell(
                onTap: away
                    ? backToLive
                    : canToggle
                    ? () => actions.toggle(index)
                    : null,
                borderRadius: BorderRadius.circular(10),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      SizedBox(width: 26, child: LiveLevelIndicator(p, accent)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: MotionSwap(
                          (index, entry),
                          panel: true,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                entry.displayTitle,
                                style: TextStyle(
                                  color: accent,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 17,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                entry.displaySubtitle,
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 13,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (canToggle && !away)
                        AnimatedRotation(
                          duration: duration,
                          curve: AppMotion.ease,
                          turns: expanded ? .5 : 0,
                          child: const Icon(
                            Icons.expand_more,
                            color: muted,
                            size: 20,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (editable && !away)
            if (!showDetails)
              actions.editSong(context, index, live: true)
            else
              IconButton(
                tooltip: 'Edit song theme',
                onPressed: () => actions.theme?.call(index),
                icon: const Icon(Icons.edit_outlined, size: 19),
              ),
          MotionSize(
            duration: AppMotion.expand,
            alignment: Alignment.centerRight,
            child: !away
                ? const SizedBox.shrink()
                : TextButton.icon(
                    onPressed: backToLive,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      foregroundColor: accent,
                    ),
                    icon: Icon(
                      behind
                          ? Icons.vertical_align_bottom_rounded
                          : Icons.vertical_align_top_rounded,
                      size: 17,
                    ),
                    label: const Text(
                      'Back to Live',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
