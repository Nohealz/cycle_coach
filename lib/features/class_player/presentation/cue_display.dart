import 'package:flutter/material.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';

/// Each cue keeps its key as it moves from the countdown to the live position.
/// Only clock text changes on a tick, so the list and pulse keep their progress.
class CueDisplay extends StatelessWidget {
  const CueDisplay(this.player, {required this.compact, super.key});
  final RidePlayer player;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = player;
    final prefs = p.preferences;
    final motion =
        !MediaQuery.disableAnimationsOf(context) && !prefs.get(Pref.reduce);
    final animate = motion && prefs.get(Pref.animate);
    final cue = p.cues;
    final now = cue.current;
    final next = cue.next;
    final accent = sectionColor(p.kind, prefs);
    final countUp = prefs.get(Pref.countUp);
    final pulsing =
        motion &&
        prefs.get(Pref.pulse) &&
        p.playing &&
        cue.remaining <= Duration(seconds: prefs.get(Pref.pulseAt));
    final rows = [
      if (p.finished ||
          (!p.waiting && now != null && now.title.trim().isNotEmpty))
        _CueRow(
          key: ValueKey<(int, String?)>((p.index, p.finished ? null : now!.id)),
          title: p.finished ? 'Class complete' : now!.title,
          complete: p.finished,
          compact: compact,
          accent: accent,
          scale: prefs.get(Pref.cueSize),
          motion: animate,
        ),
      if (!p.finished && next != null)
        _CueRow(
          key: ValueKey<(int, String?)>((p.index, next.id)),
          title: next.title,
          compact: compact,
          accent: accent,
          scale: prefs.get(Pref.cueSize),
          motion: animate,
          pulse: pulsing,
          warning:
              pulsing ||
              cue.remaining <= Duration(seconds: prefs.get(Pref.warning)),
          elapsed: countUp,
          time: durationToMMSS(
            countUp
                ? p.position - (now?.offset ?? Duration.zero)
                : Duration(
                    seconds: (cue.remaining.inMilliseconds / 1000).ceil(),
                  ),
          ),
        ),
    ];
    return AnimatedPadding(
      padding: EdgeInsets.only(bottom: rows.isEmpty ? 0 : 14),
      duration: animate ? AppMotion.advance : Duration.zero,
      curve: AppMotion.ease,
      child: _CueStack(rows, animate: animate),
    );
  }
}

/// The outgoing instruction folds upwards. Its successor moves with the fold
/// and grows in place. The new countdown opens underneath it.
class _CueStack extends StatefulWidget {
  const _CueStack(this.rows, {required this.animate});
  final List<_CueRow> rows;
  final bool animate;
  @override
  State<_CueStack> createState() => _CueStackState();
}

class _CueStackState extends State<_CueStack> {
  final list = GlobalKey<AnimatedListState>();

  @override
  void didUpdateWidget(_CueStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    final state = list.currentState;
    if (state == null || !widget.animate || !oldWidget.animate) return;
    final before = oldWidget.rows, after = widget.rows;
    for (int i = before.length - 1; i >= 0; --i) {
      final row = before[i];
      if (after.any((r) => r.key == row.key)) continue;
      state.removeItem(
        i,
        (_, animation) => ExcludeSemantics(
          child: ClipRect(
            child: SizeTransition(
              sizeFactor: animation.drive(CurveTween(curve: Curves.easeInOut)),
              axisAlignment: 1,
              child: FadeTransition(
                opacity: animation.drive(
                  CurveTween(curve: const Interval(.28, 1)),
                ),
                child: TickerMode(enabled: false, child: row),
              ),
            ),
          ),
        ),
        duration: AppMotion.advance,
      );
    }
    for (int i = 0; i < after.length; i++) {
      if (!before.any((r) => r.key == after[i].key)) {
        state.insertItem(i, duration: AppMotion.advance);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(11),
    child: widget.animate
        ? AnimatedList(
            key: list,
            padding: EdgeInsets.zero,
            primary: false,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            initialItemCount: widget.rows.length,
            itemBuilder: (_, i, animation) => SizeTransition(
              sizeFactor: animation.drive(CurveTween(curve: Curves.easeInOut)),
              axisAlignment: -1,
              child: FadeTransition(opacity: animation, child: widget.rows[i]),
            ),
          )
        : Column(children: widget.rows),
  );
}

class _CueRow extends StatelessWidget {
  const _CueRow({
    required super.key,
    required this.title,
    required this.compact,
    required this.accent,
    required this.scale,
    required this.motion,
    this.time,
    this.elapsed = false,
    this.complete = false,
    this.pulse = false,
    this.warning = false,
  });
  final String title;
  final String? time;
  final Color accent;
  final double scale;
  final bool compact, motion, elapsed, complete, pulse, warning;

  @override
  Widget build(BuildContext context) {
    final now = time == null;
    final tint = Color.alphaBlend(
      accent.withValues(alpha: now ? .15 : .055),
      ink,
    );
    return TweenAnimationBuilder<Color?>(
      duration: motion ? AppMotion.control : Duration.zero,
      curve: Curves.easeInOut,
      tween: ColorTween(end: warning ? accent : tint),
      builder: (context, color, _) => _content(context, color!),
    );
  }

  Widget _content(BuildContext context, Color fill) {
    // Change ink at the contrast crossover, not halfway through a text fade.
    final darkText = pulse || fill.computeLuminance() > .18;
    final now = time == null;
    final label = complete
        ? 'COMPLETE'
        : now
        ? 'NOW'
        : 'NEXT CUE';
    final foreground = darkText ? Colors.black : Colors.white;
    final detail = darkText ? ink : (warning ? Colors.white : accent);
    final caption = now
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(5),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: Text(label, style: accentLabel.copyWith(color: ink)),
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.keyboard_double_arrow_up_rounded,
                size: 18,
                color: detail,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(label, style: accentLabel.copyWith(color: detail)),
              ),
            ],
          );
    return _CuePanel(
      pulse: pulse,
      fill: fill,
      accent: accent,
      now: now,
      child: LayoutBuilder(
        builder: (context, box) => Padding(
          padding: EdgeInsets.fromLTRB(
            compact ? 12 : 16,
            compact ? 8 : 12,
            compact ? 10 : 14,
            compact ? 9 : 13,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (motion)
                      AnimatedSwitcher(
                        duration: AppMotion.expand,
                        switchInCurve: const Interval(
                          .5,
                          1,
                          curve: Curves.easeOut,
                        ),
                        switchOutCurve: const Interval(
                          .5,
                          1,
                          curve: Curves.easeOut,
                        ),
                        child: Align(
                          key: ValueKey(label),
                          alignment: Alignment.centerLeft,
                          child: caption,
                        ),
                      )
                    else
                      caption,
                    SizedBox(height: compact ? 4 : 6),
                    Semantics(
                      liveRegion: now,
                      child: AnimatedDefaultTextStyle(
                        duration: motion ? AppMotion.advance : Duration.zero,
                        curve: AppMotion.ease,
                        style: TextStyle(
                          fontFamily: DefaultTextStyle.of(
                            context,
                          ).style.fontFamily,
                          fontSize:
                              (now
                                  ? (compact ? 28 : 36)
                                  : (compact ? 18 : 21)) *
                              scale,
                          height: 1.1,
                          letterSpacing: now ? -.75 : -.2,
                          fontWeight: now ? FontWeight.w800 : FontWeight.w700,
                        ),
                        child: Text(title, style: TextStyle(color: foreground)),
                      ),
                    ),
                  ],
                ),
              ),
              _TimerSlot(
                time: time,
                width: (box.maxWidth * .38).clamp(23.0, 166.0),
                motion: motion,
                compact: compact,
                elapsed: elapsed,
                color: detail,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Give the title the timer's space progressively during promotion.
class _TimerSlot extends StatelessWidget {
  const _TimerSlot({
    required this.time,
    required this.width,
    required this.motion,
    required this.compact,
    required this.elapsed,
    required this.color,
  });
  final String? time;
  final bool motion, compact, elapsed;
  final double width;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final timer = time;
    return AnimatedSwitcher(
      duration: motion ? AppMotion.advance : Duration.zero,
      switchInCurve: AppMotion.ease,
      // Release the timer width just ahead of the growing instruction, so
      // a single-line cue doesn't jump onto a second line and back.
      switchOutCurve: Curves.easeInQuad,
      transitionBuilder: (child, a) => SizeTransition(
        axis: Axis.horizontal,
        axisAlignment: 1,
        sizeFactor: a,
        child: FadeTransition(
          opacity: a.drive(CurveTween(curve: const Interval(.55, 1))),
          child: ScaleTransition(
            alignment: Alignment.centerRight,
            scale: a,
            child: child,
          ),
        ),
      ),
      child: timer == null
          ? null
          : Container(
              margin: const EdgeInsets.only(left: 10),
              padding: const EdgeInsets.only(left: 12),
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: color.withValues(alpha: .32)),
                ),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width - 22),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (elapsed)
                        Text(
                          'Elapsed',
                          style: TextStyle(fontSize: 13, color: color),
                        ),
                      Text(
                        timer,
                        style: digits.copyWith(
                          fontSize: compact ? 26 : 32,
                          color: color,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _CuePanel extends StatefulWidget {
  const _CuePanel({
    required this.now,
    required this.pulse,
    required this.fill,
    required this.accent,
    required this.child,
  });
  final bool pulse, now;
  final Color accent, fill;
  final Widget child;
  @override
  State<_CuePanel> createState() => _CuePanelState();
}

class _CuePanelState extends State<_CuePanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  @override
  void initState() {
    super.initState();
    if (widget.pulse) pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_CuePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pulse != oldWidget.pulse) {
      if (widget.pulse) {
        pulse.repeat(reverse: true);
      } else {
        pulse.reset();
      }
    }
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    return AnimatedBuilder(
      animation: pulse,
      child: widget.child,
      builder: (_, child) {
        final intensity = widget.pulse
            ? Curves.easeInOut.transform(pulse.value)
            : 0.0;
        // Keep dark text readable on the dimmest part of the pulse. The
        // luminous edge stays in the same bounds to prevent layout jitter.
        final fill = widget.pulse
            ? Color.lerp(
                Color.lerp(accent, Colors.white, .24),
                Color.lerp(accent, ink, .36),
                intensity,
              )!
            : widget.fill;
        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: fill,
            border: Border(
              left: BorderSide(
                color: fill.computeLuminance() > .18
                    ? ink.withValues(alpha: .6)
                    : accent,
                width: 5,
              ),
              top: BorderSide(
                color: widget.now
                    ? Colors.transparent
                    : accent.withValues(alpha: .25),
              ),
            ),
          ),
          // Keep the foreground layer mounted across the last pulse. Removing
          // it would replace the title and timer just as the cue moves up.
          foregroundDecoration: BoxDecoration(
            border: Border.all(
              color: widget.pulse
                  ? Color.lerp(accent, Colors.white, intensity)!
                  : Colors.transparent,
              width: 3,
            ),
          ),
          child: child,
        );
      },
    );
  }
}
