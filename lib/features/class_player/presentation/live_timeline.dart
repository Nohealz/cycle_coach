import 'package:flutter/material.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'queue_browser.dart';

// Preserve which rows are folded into the pins while browsing the list.
typedef TimelineLayout = ({int? preview, int? highlight});

typedef TimelineAnchor = ({
  int index,
  Duration position,
  Size? cards,
  bool behind,
  TimelineLayout layout,
});

/// Build songs lazily on both sides of the live position. A preview keeps
/// its place until the instructor scrolls back or returns to live.
class LiveTimeline extends StatelessWidget {
  const LiveTimeline(
    this.p, {
    super.key,
    required this.section,
    required this.anchor,
    required this.scroll,
    required this.actions,
    required this.turnOffRepeat,
    required this.backToLive,
    required this.expanded,
  });
  final RidePlayer p;
  final PlaylistKind? section;
  final TimelineAnchor? anchor;
  final ScrollController scroll;

  static TimelineLayout layoutFor(RidePlayer p) {
    final afterLast = p.cues.next == null && !p.finished;
    final showNext = afterLast && p.preferences.get(Pref.nextTrack);
    // A manual boundary is not a promise that music is about to start.
    final preview =
        showNext &&
            p.hasStarted &&
            !p.waiting &&
            (p.boundary == Boundary.advance || p.boundary == Boundary.repeat)
        ? p.nextIndex
        : null;
    return (
      preview: preview,
      highlight: showNext && preview == null && p.boundary != Boundary.repeat
          ? p.nextIndex
          : null,
    );
  }

  final TrackActions actions;
  final ValueChanged<PlaylistKind> turnOffRepeat;
  final VoidCallback backToLive;
  final int? expanded;

  void showHistory(BuildContext context) {
    if (scroll.positions.length != 1) return;
    final position = scroll.position;
    final target = (-position.viewportDimension * .78).clamp(
      position.minScrollExtent,
      0.0,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(target);
    } else {
      scroll.animateTo(
        target,
        duration: AppMotion.section,
        curve: AppMotion.ease,
      );
    }
  }

  Widget historyLink(BuildContext context, int first) {
    final behind = anchor?.behind ?? false;
    final color = behind ? sectionColor(p.kind, p.preferences) : muted;
    final label = behind || first == 0
        ? (hasLiveDetails(p) ? 'Upcoming cues' : 'Live position')
        : first == 1
        ? '1 earlier song'
        : '$first earlier songs';
    return MotionReveal(
      open: first > 0,
      child: Row(
        children: [
          const Expanded(child: Divider()),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: color),
            icon: AnimatedRotation(
              turns: behind ? 0 : .5,
              duration: AppMotion.duration(context, AppMotion.control),
              child: const Icon(Icons.expand_more, size: 17),
            ),
            label: AnimatedSwitcher(
              duration: AppMotion.duration(context, AppMotion.expand),
              // Let the switcher key each transition independently. Skipping
              // back can restore the same label before its first fade ends.
              transitionBuilder: (child, animation) =>
                  FadeTransition(opacity: animation, child: child),
              switchInCurve: const Interval(.5, 1),
              switchOutCurve: const Interval(.5, 1),
              child: Text(
                label,
                key: ValueKey(label),
                style: const TextStyle(fontSize: 13),
              ),
            ),
            onPressed: behind ? backToLive : () => showHistory(context),
          ),
          const Expanded(child: Divider()),
        ],
      ),
    );
  }

  static bool hasLiveDetails(RidePlayer p) {
    final next = p.cues.next;
    return next != null && (!p.hasStarted || next != p.entry.cues.last);
  }

  List<CueCard> _upcoming(int index) {
    final cues = p.queue[index].entry.cues;
    if (cues.isEmpty) return const [];
    if (!p.hasStarted && section != null) return cues;
    if (index == p.index) {
      if (cues.last.offset <= p.position) return const [];
      // Keep an anchored preview steady while reading ahead. The last cue
      // still closes the row, even while a preview is open.
      final after = anchor?.index == index ? anchor!.position : p.position;
      final upcoming = cues.where((cue) => cue.offset > after);
      // The countdown owns the first cue during live playback. The stopped
      // editor and section browser still need the complete list.
      final live =
          section == null &&
          p.hasStarted &&
          (anchor == null || anchor!.index == index);
      return (live ? upcoming.skip(1) : upcoming).toList(growable: false);
    }
    return cues;
  }

  @override
  Widget build(BuildContext context) {
    final kind = section;
    final first = kind == null ? anchor?.index ?? p.index : p.first(kind);
    final limit = kind == null
        ? p.queue.length
        : p.queue.indexWhere((q) => q.kind != kind, first);
    final count = (limit < 0 ? p.queue.length : limit) - first;
    final layout = anchor?.layout ?? layoutFor(p);
    final preview = layout.preview;

    Widget buildTrack(int index) {
      final track = p.queue[index];
      final lead = kind == null && index == first;
      final cues = _upcoming(index);
      final inPanel = kind == null && index == preview && !lead;
      final divide =
          kind == null &&
          index > first &&
          !inPanel &&
          track.kind != p.queue[index - 1].kind;
      return MotionSize(
        alignment: Alignment.topCenter,
        child: Column(
          children: [
            if (index > 0 && track.kind != p.queue[index - 1].kind)
              MotionReveal(open: divide, child: _SectionBreak(p, track.kind)),
            TimelineTrack(
              p,
              index,
              expanded:
                  cues.isNotEmpty &&
                  (expanded == index ||
                      (lead && expanded != null && expanded! < first)),
              cues: cues,
              lead: lead,
              highlighted: kind == null && index == layout.highlight,
              headerInPanel: inPanel || lead,
              actions: actions,
            ),
            if (p.repeatsAt(index))
              TextButton.icon(
                onPressed: p.locked || p.busy
                    ? null
                    : () => turnOffRepeat(track.kind),
                style: TextButton.styleFrom(
                  foregroundColor: sectionColor(track.kind, p.preferences),
                ),
                icon: const Icon(Icons.repeat_rounded, size: 20),
                label: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    Text('${track.kind.label}-workout repeats'),
                    if (lead &&
                        index == p.index &&
                        p.cues.next == null &&
                        preview == null)
                      TrackCountdown(
                        p,
                        color: sectionColor(track.kind, p.preferences),
                      ),
                  ],
                ),
              ),
            if (lead &&
                index == p.index &&
                p.nextIndex == null &&
                p.cues.next == null &&
                !p.finished)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.flag_outlined, color: aqua, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'FINISH',
                        style: accentLabel.copyWith(color: aqua),
                      ),
                    ),
                    TrackCountdown(p, color: aqua),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return _TrackList(
      first: first,
      count: count,
      scroll: kind == null ? scroll : null,
      header: kind == null
          ? historyLink(context, first)
          : _SectionBreak(p, kind, count: count),
      history: (index) {
        final track = p.queue[index];
        return Column(
          key: ValueKey('earlier-$index'),
          children: [
            if (index == 0 || track.kind != p.queue[index - 1].kind)
              _SectionBreak(p, track.kind, past: true),
            _EarlierSong(
              track.entry,
              open: expanded == index,
              onToggle: () => actions.toggle(index),
            ),
          ],
        );
      },
      lead: buildTrack(first),
      buildTrack: buildTrack,
      animate: kind == null && !MediaQuery.disableAnimationsOf(context),
    );
  }
}

/// Key tracks by queue position, not by their slot on screen. As the old lead
/// folds up, the other rows keep their own state and travel with the list.
class _TrackList extends StatefulWidget {
  const _TrackList({
    required this.first,
    required this.count,
    required this.scroll,
    required this.header,
    required this.lead,
    required this.buildTrack,
    required this.history,
    required this.animate,
  });
  final int first, count;
  final ScrollController? scroll;
  final Widget header, lead;
  final Widget Function(int) buildTrack, history;
  final bool animate;
  @override
  State<_TrackList> createState() => _TrackListState();
}

class _TrackListState extends State<_TrackList> {
  // Keep at most one outgoing row, including on rapid skips. Never rebuild
  // it from the new playhead or let it handle taps after the song changes.
  ({int index, Widget child})? leaving;
  bool entering = false;

  @override
  void didUpdateWidget(_TrackList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.animate) {
      leaving = null;
      entering = false;
    } else if (widget.first != oldWidget.first) {
      entering = widget.first < oldWidget.first;
      leaving = entering
          ? null
          : (index: oldWidget.first, child: oldWidget.lead);
    }
  }

  @override
  Widget build(BuildContext context) {
    final old = leaving;
    final start = old == null ? 1 : 2;
    // Let history grow backwards. Offset zero stays at the live boundary,
    // independent of row heights, expanded cues or the length of the class.
    const center = ValueKey('live-boundary');
    return CustomScrollView(
      key: const ValueKey('timeline'),
      controller: widget.scroll,
      primary: false,
      center: center,
      slivers: [
        if (widget.scroll != null && widget.first > 0)
          SliverList.builder(
            itemCount: widget.first,
            itemBuilder: (_, i) => widget.history(widget.first - 1 - i),
          ),
        SliverPadding(
          key: center,
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 16),
          sliver: SliverList.builder(
            itemCount: widget.count + start,
            findChildIndexCallback: (key) {
              final index = (key as ValueKey<int>).value;
              if (index == -1) return 0;
              if (index == old?.index) return 1;
              final offset = index - widget.first;
              return offset < 0 || offset >= widget.count
                  ? null
                  : start + offset;
            },
            itemBuilder: (context, row) {
              if (row == 0) {
                return KeyedSubtree(
                  key: const ValueKey(-1),
                  child: widget.header,
                );
              }
              final departing = row < start;
              final index = departing ? old!.index : widget.first + row - start;
              final lead = index == widget.first;
              final child = departing
                  ? old!.child
                  : lead
                  ? widget.lead
                  : widget.buildTrack(index);
              return TweenAnimationBuilder<double>(
                key: ValueKey(index),
                duration: widget.animate ? AppMotion.advance : Duration.zero,
                curve: AppMotion.ease,
                tween: Tween(
                  begin: entering && lead ? 0.0 : 1.0,
                  end: departing ? 0.0 : 1.0,
                ),
                onEnd: () {
                  if (departing && leaving?.index == index) {
                    setState(() => leaving = null);
                  } else if (lead) {
                    entering = false;
                  }
                },
                child: IgnorePointer(
                  ignoring: departing,
                  child: ExcludeSemantics(excluding: departing, child: child),
                ),
                builder: (_, amount, item) => ClipRect(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    heightFactor: amount,
                    child: Opacity(opacity: amount, child: item),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// A previous placement is read-only. Its title and cues never issue a
/// playback command, even if the same recording occurs again later.
class _EarlierSong extends StatelessWidget {
  const _EarlierSong(this.entry, {required this.open, required this.onToggle});
  final Entry entry;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final cues = entry.cues;
    final duration = AppMotion.duration(context, AppMotion.expand);
    return AnimatedContainer(
      duration: duration,
      curve: AppMotion.ease,
      decoration: BoxDecoration(
        color: open ? panel : Colors.transparent,
        border: const Border(bottom: BorderSide(color: Colors.white12)),
      ),
      child: Column(
        children: [
          Semantics(
            expanded: cues.isEmpty ? null : open,
            child: InkWell(
              onTap: cues.isEmpty ? null : () => toggle(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_outline,
                      color: muted,
                      size: 17,
                      semanticLabel: 'Earlier song',
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.displayTitle,
                            maxLines: open ? null : 1,
                            overflow: open ? null : TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: muted,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            [
                              entry.displaySubtitle,
                              if (cues.isNotEmpty) cueCount(cues.length),
                            ].join(' · '),
                            maxLines: open ? null : 1,
                            overflow: open ? null : TextOverflow.ellipsis,
                            style: const TextStyle(color: muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      durationToMMSS(entry.song.duration),
                      style: digits.copyWith(fontSize: 12, color: muted),
                    ),
                    const SizedBox(width: 6),
                    if (cues.isNotEmpty)
                      AnimatedRotation(
                        turns: open ? .5 : 0,
                        curve: AppMotion.ease,
                        duration: duration,
                        child: const Icon(
                          Icons.expand_more,
                          color: muted,
                          size: 19,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          MotionReveal(
            open: open,
            child: Builder(
              builder: (_) => Padding(
                padding: const EdgeInsets.only(left: 35, right: 12, bottom: 5),
                child: Column(
                  children: [
                    for (final cue in cues) ...[
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              durationToMMSS(cue.offset),
                              style: digits.copyWith(
                                color: muted,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                cue.title,
                                style: const TextStyle(fontSize: 14),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // History grows upward. Bring a tall disclosure's heading back into view
  // once it opens, unless the user has already started another gesture.
  Future<void> toggle(BuildContext context) async {
    final position = Scrollable.of(context).position;
    final before = position.pixels;
    final delay = AppMotion.duration(context, AppMotion.expand);
    final duration = AppMotion.duration(context, AppMotion.control);
    onToggle();
    if (open) return;
    if (delay != Duration.zero) await Future<void>.delayed(delay);
    await WidgetsBinding.instance.endOfFrame;
    if (!context.mounted ||
        !(context.widget as _EarlierSong).open ||
        position.pixels != before ||
        position.isScrollingNotifier.value) {
      return;
    }
    await Scrollable.ensureVisible(
      context,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      duration: duration,
      curve: AppMotion.ease,
    );
  }
}

class _SectionBreak extends StatelessWidget {
  const _SectionBreak(this.p, this.kind, {this.count, this.past = false});
  final bool past;
  final RidePlayer p;
  final PlaylistKind kind;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final color = past ? muted : sectionColor(kind, p.preferences);
    final label = kind.title.toUpperCase();
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 16),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            Expanded(child: Divider(color: color)),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .78),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Text(
                  count == null ? label : '$label · ${trackCount(count!)}',
                  textAlign: TextAlign.center,
                  style: accentLabel.copyWith(color: color),
                ),
              ),
            ),
            Expanded(child: Divider(color: color)),
          ],
        ),
      ),
    );
  }
}
