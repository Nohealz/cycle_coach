import 'package:flutter/material.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'queue_browser.dart';

/// Each cue keeps its key as it moves from the countdown to the live position.
/// Only clock text changes on a tick, so the list and pulse keep their progress.
class CueDisplay extends StatelessWidget {
  const CueDisplay(
    this.player, {
    required this.compact,
    required this.preview,
    required this.togglePreview,
    required this.expanded,
    required this.actions,
    super.key,
  });
  final RidePlayer player;
  final bool compact, expanded;
  final int? preview;
  final ValueChanged<int> togglePreview;
  final TrackActions actions;

  @override
  Widget build(BuildContext context) {
    final p = player;
    final prefs = p.preferences;
    final motion =
        !MediaQuery.disableAnimationsOf(context) && !prefs.get(Pref.reduce);
    final animate = motion && prefs.get(Pref.animate);
    final cue = p.cues;
    final now = cue.current;
    final currentIndex = p.index;
    final next = cue.next;
    final accent = sectionColor(p.kind, prefs);
    final countUp = prefs.get(Pref.countUp);
    final canPulse = motion && prefs.get(Pref.pulse) && p.playing;
    final pulsing = canPulse && cue.warnsWithin(prefs.get(Pref.pulseAt));
    final hasNow = !p.waiting && now != null && now.title.trim().isNotEmpty;
    final upcoming = preview;
    String countdown(Duration left) =>
        durationToMMSS(Duration(seconds: (left.inMilliseconds / 1000).ceil()));

    // Match the first cue to its eventual live row, even if the same
    // recording or cue ID appears on several placements in the queue.
    _CueRow nextSong(int index) {
      final remaining = p.length - p.position;
      final warning = remaining <= Duration(seconds: prefs.get(Pref.warning));
      final track = p.queue[index];
      final entry = track.entry;
      final first = entry.cues.firstOrNull;
      final repeat = p.boundary == Boundary.repeat;
      final sameSong = repeat && index == p.index;
      return _CueRow(
        key: repeat
            ? ValueKey(('repeat', index, first?.id))
            : ValueKey<(int, String?)>((index, first?.id)),
        title: first?.title ?? (sameSong ? 'Repeat this song' : ''),
        label: repeat
            ? 'REPEAT'
            : track.kind == p.kind
            ? 'NEXT TRACK'
            : 'NEXT SECTION',
        section: track.kind != p.kind ? track.kind.title : null,
        offset: first?.offset,
        time: countdown(remaining),
        compact: compact,
        accent: sectionColor(track.kind, prefs),
        scale: prefs.get(Pref.cueSize),
        motion: animate,
        pulse: canPulse && warning && remaining > Duration.zero,
        warning: warning,
        expanded: !repeat && first != null ? expanded : null,
        onTap: !repeat && first != null ? () => togglePreview(index) : null,
        song: sameSong
            ? null
            : _SongLine(
                entry: entry,
                issue: p.trackProblems[entry.song.id],
                artwork: timelineArtwork(context, p, index),
                trailing: repeat
                    ? null
                    : first != null
                    ? AnimatedRotation(
                        turns: expanded ? .5 : 0,
                        duration: animate ? AppMotion.expand : Duration.zero,
                        curve: AppMotion.ease,
                        child: const Icon(Icons.expand_more),
                      )
                    : IconButton(
                        tooltip: 'Play this track',
                        onPressed: p.locked || p.busy
                            ? null
                            : () => actions.play(index),
                        icon: const Icon(Icons.play_circle_outline),
                      ),
              ),
      );
    }

    final rows = [
      if (p.finished || hasNow)
        _CueRow(
          key: ValueKey<(int, String?)>((p.index, p.finished ? null : now?.id)),
          title: p.finished ? 'Class complete' : now?.title ?? '',
          onTap: now != null && actions.edit != null
              ? () => actions.edit?.call(currentIndex, now)
              : null,
          menu: now == null
              ? null
              : actions.cueMenu(context, currentIndex, now),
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
          warning: pulsing || cue.warnsWithin(prefs.get(Pref.warning)),
          elapsed: countUp,
          time: countUp
              ? durationToMMSS(p.position - (now?.offset ?? Duration.zero))
              : countdown(cue.remaining),
        )
      else if (!p.finished && !p.waiting && upcoming != null)
        nextSong(upcoming),
    ];
    return AnimatedPadding(
      padding: EdgeInsets.only(bottom: rows.isEmpty ? 0 : 8),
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
  final list = GlobalKey<SliverAnimatedListState>();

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
                child: IgnorePointer(
                  child: TickerMode(enabled: false, child: row),
                ),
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
        ? CustomScrollView(
            primary: false,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            slivers: [
              SliverAnimatedList(
                key: list,
                initialItemCount: widget.rows.length,
                // Keep the promoted row mounted when the outgoing slot closes.
                findChildIndexCallback: (key) {
                  final index = widget.rows.indexWhere((row) => row.key == key);
                  return index < 0 ? null : index;
                },
                itemBuilder: (_, i, animation) => SizeTransition(
                  key: widget.rows[i].key,
                  sizeFactor: animation.drive(
                    CurveTween(curve: Curves.easeInOut),
                  ),
                  axisAlignment: -1,
                  child: FadeTransition(
                    opacity: animation,
                    child: widget.rows[i],
                  ),
                ),
              ),
            ],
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
    this.label = 'NEXT CUE',
    this.song,
    this.offset,
    this.section,
    this.onTap,
    this.menu,
    this.expanded,
    this.elapsed = false,
    this.complete = false,
    this.pulse = false,
    this.warning = false,
  });
  final String title, label;
  final String? time, section;
  final _SongLine? song;
  final Duration? offset;
  final VoidCallback? onTap;
  final Widget? menu;
  final bool? expanded;
  final Color accent;
  final double scale;
  final bool compact, motion, elapsed, complete, pulse, warning;
  bool get now => time == null;
  bool get hasTitle => title.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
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
    final foreground = darkText ? Colors.black : Colors.white;
    final detail = darkText ? ink : (warning ? Colors.white : accent);
    final instruction = _instruction(context, foreground, detail);
    final captionRow = _metadata(darkText, detail);
    return _CuePanel(
      pulse: pulse,
      fill: fill,
      accent: accent,
      now: now,
      child: Semantics(
        expanded: expanded,
        child: InkWell(
          onTap: onTap,
          child: LayoutBuilder(
            builder: (context, box) => Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 12 : 16,
                compact ? 7 : 10,
                compact ? 10 : 14,
                compact ? 7 : 10,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MotionReveal(
                    open: hasTitle || !now,
                    child: Row(
                      children: [
                        Expanded(child: instruction),
                        if (menu != null) menu!,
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
                  captionRow,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _instruction(BuildContext context, Color foreground, Color detail) {
    final label = complete
        ? 'COMPLETE'
        : now
        ? 'NOW'
        : this.label;
    final delayed = offset != null && offset! > Duration.zero;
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
                song == null
                    ? Icons.keyboard_double_arrow_up_rounded
                    : Icons.queue_music_rounded,
                size: 18,
                color: detail,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Wrap(
                  spacing: 8,
                  children: [
                    Text(label, style: accentLabel.copyWith(color: detail)),
                    if (section != null)
                      Text(
                        section!.toUpperCase(),
                        style: accentLabel.copyWith(
                          letterSpacing: .5,
                          color: detail.withValues(alpha: .85),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
    // Promote in place. The countdown gives up horizontal space as its
    // caption folds away and the NOW badge slides in beside the same title.
    final inline = now && !complete;
    final heading = inline
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              caption,
              if (hasTitle) const SizedBox(height: 3),
              if (delayed)
                Text(
                  'First cue at ${durationToMMSS(offset!)}',
                  style: digits.copyWith(fontSize: 13, color: detail),
                ),
            ],
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (motion)
          AnimatedSwitcher(
            duration: AppMotion.advance,
            switchInCurve: AppMotion.ease,
            switchOutCurve: Curves.easeInOut,
            transitionBuilder: (child, animation) => SizeTransition(
              sizeFactor: animation,
              axisAlignment: -1,
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: heading,
          )
        else if (heading != null)
          heading,
        if (hasTitle)
          Row(
            key: const ValueKey('instruction'),
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(end: inline ? 1.0 : 0.0),
                duration: motion ? AppMotion.advance : Duration.zero,
                curve: AppMotion.ease,
                child: inline
                    ? Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: SizedBox(
                          width: 52,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: caption,
                          ),
                        ),
                      )
                    : null,
                builder: (_, fraction, child) => ClipRect(
                  child: Align(
                    widthFactor: fraction,
                    alignment: Alignment.centerRight,
                    child: Opacity(opacity: fraction, child: child),
                  ),
                ),
              ),
              Expanded(
                child: Semantics(
                  liveRegion: now,
                  child: AnimatedDefaultTextStyle(
                    duration: motion ? AppMotion.advance : Duration.zero,
                    curve: AppMotion.ease,
                    style: TextStyle(
                      fontFamily: DefaultTextStyle.of(context).style.fontFamily,
                      fontSize:
                          (now ? (compact ? 21 : 24) : (compact ? 17 : 19)) *
                          scale,
                      height: 1.15,
                      letterSpacing: now ? -.45 : -.2,
                      fontWeight: now ? FontWeight.w800 : FontWeight.w700,
                    ),
                    child: Text(title, style: TextStyle(color: foreground)),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  Widget _metadata(bool darkText, Color detail) {
    return MotionSize(
      alignment: Alignment.topLeft,
      duration: AppMotion.advance,
      child: song == null
          ? const SizedBox.shrink()
          : Padding(
              padding: EdgeInsets.only(top: hasTitle ? 7 : 0),
              child: IconTheme.merge(
                data: IconThemeData(color: detail, size: 20),
                child: DefaultTextStyle.merge(
                  style: TextStyle(
                    color: darkText ? ink : Colors.white,
                    fontSize: 14,
                    height: 1.25,
                  ),
                  child: song!,
                ),
              ),
            ),
    );
  }
}

class _SongLine extends StatelessWidget {
  const _SongLine({
    required this.entry,
    this.artwork,
    this.trailing,
    this.issue,
  });
  final Entry entry;
  final Widget? artwork, trailing;
  final String? issue;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style;
    final secondary = style.copyWith(
      fontSize: 13,
      color: style.color!.withValues(alpha: .78),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (artwork != null)
              SizedBox.square(dimension: 30, child: FittedBox(child: artwork))
            else
              const Icon(Icons.music_note_rounded, size: 17),
            const SizedBox(width: 7),
            Expanded(
              key: const ValueKey('song-text'),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      entry.displayTitle,
                      style: style.copyWith(fontWeight: FontWeight.w700),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text('  ·  ', style: secondary),
                  Flexible(
                    child: Text(
                      entry.displaySubtitle,
                      style: secondary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
        if (issue != null) Text(issue!, style: style),
      ],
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
                          fontSize: compact ? 25 : 28,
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
