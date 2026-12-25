import 'dart:async';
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
    required this.review,
  });
  final RidePlayer p;
  final bool away, checking;
  final VoidCallback backToLive;
  final ValueChanged<String> review;
  @override
  Widget build(BuildContext context) {
    final accent = sectionColor(p.kind, p.preferences);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MotionReveal(open: away, child: returnButton(accent)),
        const Divider(height: 1),
        AbsorbPointer(
          absorbing: checking,
          child: ListenableBuilder(
            listenable: p,
            builder: (_, _) =>
                Transport(p, key: ValueKey(p.index), review: review),
          ),
        ),
        MotionReveal(open: p.showWorkoutStart, child: startButton()),
      ],
    );
  }

  Widget startButton() {
    final color = sectionColor(PlaylistKind.workout, p.preferences);
    final fade = p.preferences.get(Pref.fade);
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
            (p.startingWorkout, p.playing),
            child: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(p.startingWorkout ? 'Starting Workout…' : 'Start Workout'),
                if (p.playing && !p.startingWorkout && fade > 0 && p.canFade)
                  Text(
                    '  ·  ${fade}s fade',
                    style: const TextStyle(fontSize: 12),
                  ),
              ],
            ),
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
          child: MotionSwap(
            (p.index, p.cues.current?.id),
            child: Text(
              p.cues.current?.title ?? p.entry.displayTitle,
              textAlign: TextAlign.end,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: const TextStyle(fontSize: 12, color: muted),
            ),
          ),
        ),
      ],
    ),
  );
}
