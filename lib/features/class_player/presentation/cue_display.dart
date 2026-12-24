import 'package:flutter/material.dart';
import 'package:cycle_coach/features/create_class/presentation/music_tile.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';

/// The next card enters from below and exits upward as its cue becomes current.
/// Countdown ticks never replace the card or restart its pulse.
class CueDisplay extends StatelessWidget {
  const CueDisplay(this.player, {required this.compact, super.key});
  final RidePlayer player;
  final bool compact;
  static Widget _reveal(Widget child, Animation<double> animation) =>
      SizeTransition(
        axisAlignment: -1,
        sizeFactor: animation,
        child: FadeTransition(opacity: animation, child: child),
      );

  @override
  Widget build(BuildContext context) {
    final p = player, prefs = p.preferences, cue = p.cues;
    final accent = sectionColor(p.kind, prefs);
    final current = cue.current;
    final next = cue.next;
    final motion =
        !MediaQuery.disableAnimationsOf(context) && !prefs.get(Pref.reduce);
    final animate = motion && prefs.get(Pref.animate);
    final size = prefs.get(Pref.cueSize);
    final warning =
        next != null &&
        cue.remaining <= Duration(seconds: prefs.get(Pref.warning));
    final pulsing =
        motion &&
        prefs.get(Pref.pulse) &&
        p.playing &&
        next != null &&
        cue.remaining <= Duration(seconds: prefs.get(Pref.pulseAt));
    final emphasis = warning || pulsing;
    final upcoming = p.nextIndex;
    final following = upcoming == null ? null : p.queue[upcoming];
    final nextSection = following != null && following.kind != p.kind;
    final time = next == null ? p.length - p.position : cue.remaining;
    final elapsed = p.position - (current?.offset ?? Duration.zero);
    final countUp = next != null && prefs.get(Pref.countUp);
    final shown = countUp
        ? elapsed
        : Duration(seconds: (time.inMilliseconds / 1000).ceil());
    final showDetails = prefs.get(Pref.nextTrack);
    final label = next != null
        ? 'NEXT CUE'
        : following == null
        ? 'FINISH'
        : p.boundary == Boundary.repeat
        ? 'REPEAT PRE'
        : nextSection
        ? 'NEXT SECTION'
        : 'NEXT TRACK';
    final title =
        next?.title ??
        (following == null
            ? 'End of class'
            : !showDetails
            ? following.kind.title
            : following.entry.displayTitle);
    final sub = next != null
        ? (countUp ? 'Elapsed' : null)
        : following == null
        ? null
        : [
            if (nextSection) following.kind.title,
            if (p.boundary == Boundary.hold) 'Wait for start',
            if (showDetails) following.entry.displaySubtitle,
          ].join(' · ');
    final nextAccent = following == null
        ? aqua
        : sectionColor(following.kind, prefs);
    final pad = compact ? 14.0 : 20.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSwitcher(
          duration: animate ? AppMotion.expand : Duration.zero,
          switchInCurve: AppMotion.ease,
          switchOutCurve: Curves.easeInOut,
          transitionBuilder: _reveal,
          child:
              p.finished ||
                  (!p.waiting &&
                      current != null &&
                      current.title.trim().isNotEmpty)
              ? AnimatedContainer(
                  duration: animate
                      ? const Duration(milliseconds: 350)
                      : Duration.zero,
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: EdgeInsets.all(pad),
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(
                      accent.withValues(alpha: 0.065),
                      panel,
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        p.finished ? 'COMPLETE' : 'NOW',
                        style: accentLabel.copyWith(color: accent),
                      ),
                      const SizedBox(height: 8),
                      Semantics(
                        liveRegion: true,
                        child: _Slide(
                          enabled: animate,
                          child: Text(
                            p.finished ? 'Class complete' : current!.title,
                            key: ValueKey((
                              p.index,
                              current?.id,
                              current?.title,
                              p.finished,
                            )),
                            style: TextStyle(
                              fontSize: (compact ? 29 : 40) * size,
                              fontWeight: FontWeight.w800,
                              height: 1.08,
                              letterSpacing: -0.9,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : null,
        ),
        _Slide(
          enabled: animate,
          child: _CuePanel(
            key: ValueKey((p.index, next?.id, upcoming, label)),
            pulse: pulsing,
            active: emphasis,
            accent: next == null ? nextAccent : accent,
            motion: animate,
            track: next == null,
            child: Padding(
              padding: EdgeInsets.all(pad - 2),
              child: Row(
                children: [
                  if (!compact &&
                      next == null &&
                      following != null &&
                      showDetails &&
                      prefs.get(Pref.artwork) &&
                      !p.disconnected &&
                      !p.silent &&
                      following.entry.song.source == p.music.source &&
                      p.music.device != null) ...[
                    TrackArtwork(
                      key: ValueKey(following.entry.song.id),
                      entry: following.entry,
                      device: p.music.device,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (next == null) ...[
                              Icon(
                                following == null
                                    ? Icons.flag_outlined
                                    : Icons.queue_music_rounded,
                                color: nextAccent,
                                size: 20,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Expanded(
                              child: Text(
                                label,
                                style: accentLabel.copyWith(
                                  color: emphasis
                                      ? ink
                                      : next == null
                                      ? nextAccent
                                      : accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          title,
                          style: TextStyle(
                            fontSize: (compact ? 17 : 20) * size,
                            height: 1.15,
                            fontWeight: FontWeight.w700,
                            color: emphasis ? ink : Colors.white,
                          ),
                        ),
                        if (sub != null && sub.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              sub,
                              style: TextStyle(
                                fontSize: 13,
                                color: emphasis ? ink : muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    fit: FlexFit.loose,
                    flex: 2,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          durationToMMSS(shown),
                          style: digits.copyWith(
                            fontSize: compact ? 26 : 32,
                            color: emphasis
                                ? ink
                                : next == null
                                ? nextAccent
                                : Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Slide extends StatelessWidget {
  const _Slide({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return MotionSize(
      alignment: Alignment.centerLeft,
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 430),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.centerLeft,
            children: [...previous, ?current],
          ),
          transitionBuilder: (child, animation) => AnimatedBuilder(
            animation: animation,
            child: child,
            builder: (_, c) => FractionalTranslation(
              translation: Offset(
                0,
                (1 - animation.value) *
                    (animation.status == AnimationStatus.reverse
                        ? -0.65
                        : 0.65),
              ),
              child: FadeTransition(opacity: animation, child: c),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _CuePanel extends StatefulWidget {
  const _CuePanel({
    super.key,
    required this.pulse,
    required this.active,
    required this.track,
    required this.motion,
    required this.accent,
    required this.child,
  });
  final bool pulse, active, track, motion;
  final Color accent;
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
            : accent;
        return AnimatedContainer(
          padding: EdgeInsets.all(widget.pulse ? 0 : 2),
          duration: widget.motion && !widget.pulse
              ? const Duration(milliseconds: 200)
              : Duration.zero,
          width: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(17),
            color: widget.active
                ? fill
                : widget.track
                ? ink
                : panel,
            boxShadow: widget.pulse
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: .14 + .45 * intensity),
                      blurRadius: 4 + 8 * intensity,
                    ),
                  ]
                : null,
            border: Border.all(
              strokeAlign: BorderSide.strokeAlignInside,
              width: widget.pulse ? 3 : 1,
              color: widget.pulse
                  ? Color.lerp(accent, Colors.white, intensity)!
                  : widget.track
                  ? accent.withValues(alpha: 0.65)
                  : Colors.transparent,
            ),
          ),
          child: child,
        );
      },
    );
  }
}
