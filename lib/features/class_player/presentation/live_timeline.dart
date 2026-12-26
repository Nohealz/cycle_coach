import 'package:flutter/material.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'cue_display.dart';
import 'queue_browser.dart';

// Freeze the rows displaced by the coaching panel while browsing ahead.
typedef TimelineLayout = ({bool foldCurrent, int? preview, int? highlight});

typedef TimelineAnchor = ({
  int index,
  Duration position,
  Size? cards,
  TimelineLayout layout,
});

/// Build track rows lazily. When the instructor scrolls away, keep the
/// leading row and its height stable until they return to the top.
class LiveTimeline extends StatelessWidget {
  const LiveTimeline(
    this.p, {
    super.key,
    required this.section,
    required this.anchor,
    required this.scroll,
    required this.cardsKey,
    required this.actions,
    required this.turnOffRepeat,
    required this.expanded,
    required this.compact,
  });
  final RidePlayer p;
  final PlaylistKind? section;
  final TimelineAnchor? anchor;
  final ScrollController scroll;
  final GlobalKey cardsKey;

  static TimelineLayout layoutFor(RidePlayer p) {
    final afterLast = p.cues.next == null && !p.finished;
    final fold = afterLast && p.hasStarted && !p.waiting;
    final showNext = afterLast && p.preferences.get(Pref.nextTrack);
    // A manual boundary is not a promise that music is about to start.
    final preview =
        fold &&
            showNext &&
            (p.boundary == Boundary.advance || p.boundary == Boundary.repeat)
        ? p.nextIndex
        : null;
    return (
      foldCurrent: fold,
      preview: preview,
      highlight: showNext && preview == null && p.boundary != Boundary.repeat
          ? p.nextIndex
          : null,
    );
  }

  final TrackActions actions;
  final ValueChanged<PlaylistKind> turnOffRepeat;
  final int? expanded;
  final bool compact;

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
    // Earlier songs in this section are still ahead on the next pass of a loop.
    if (p.hasStarted &&
        index < p.index &&
        !(p.queue[index].kind == p.kind && p.repeats(p.kind))) {
      return const [];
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
    // Keep a changing cue from pushing the song being read out of view.
    Widget coachingCards() {
      final panel = ListenableBuilder(
        listenable: p,
        builder: (_, _) => CueDisplay(
          p,
          compact: compact,
          foldCurrent: layout.foldCurrent && first == p.index,
          preview: first == p.index && p.cues.next == null ? preview : null,
          expanded: expanded == preview,
          actions: actions,
        ),
      );
      return LayoutBuilder(
        builder: (context, box) {
          final size = anchor?.cards;
          final fixed = size != null && size.width == box.maxWidth;
          return SizedBox(
            key: cardsKey,
            height: fixed ? size.height : null,
            child: fixed
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topCenter,
                    child: SizedBox(width: size.width, child: panel),
                  )
                : panel,
          );
        },
      );
    }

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
              expanded: expanded == index && cues.isNotEmpty,
              cues: cues,
              lead: lead,
              highlighted: kind == null && index == layout.highlight,
              headerInPanel: inPanel || (lead && layout.foldCurrent),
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
          ? coachingCards()
          : _SectionBreak(p, kind, count: count),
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
    required this.animate,
  });
  final int first, count;
  final ScrollController? scroll;
  final Widget header, lead;
  final Widget Function(int) buildTrack;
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
    return ListView.builder(
      key: const ValueKey('timeline'),
      controller: widget.scroll,
      primary: false,
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 16),
      itemCount: widget.count + start,
      findChildIndexCallback: (key) {
        final index = (key as ValueKey<int>).value;
        if (index == -1) return 0;
        if (index == old?.index) return 1;
        final offset = index - widget.first;
        return offset < 0 || offset >= widget.count ? null : start + offset;
      },
      itemBuilder: (context, row) {
        if (row == 0) {
          return KeyedSubtree(key: const ValueKey(-1), child: widget.header);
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
    );
  }
}

class _SectionBreak extends StatelessWidget {
  const _SectionBreak(this.p, this.kind, {this.count});
  final RidePlayer p;
  final PlaylistKind kind;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final color = sectionColor(kind, p.preferences);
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
