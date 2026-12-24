import 'package:flutter/material.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'cue_display.dart';
import 'queue_browser.dart';

typedef TimelineAnchor = ({int index, Duration position, Size? cards});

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
  final TrackActions actions;
  final VoidCallback turnOffRepeat;
  final int? expanded;
  final bool compact;

  List<CueCard> _upcoming(int index) {
    final cues = p.queue[index].entry.cues;
    if (cues.isEmpty) return const [];
    if (index == p.index) {
      if (cues.last.offset <= p.position) return const [];
      // Keep an anchored preview steady while reading ahead. The last cue
      // still closes the row, even while a preview is open.
      final after = anchor?.index == index ? anchor!.position : p.position;
      return cues.where((cue) => cue.offset > after).toList(growable: false);
    }
    // Earlier pre-workout songs are still ahead on the next pass of a loop.
    if (p.hasStarted &&
        index < p.index &&
        !(p.kind == PlaylistKind.pre && p.repeatsPre)) {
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
    return ListView.builder(
      key: const ValueKey('timeline'),
      // An outgoing preview can coexist with the live list until it fades.
      // Only the live list owns the scroll position and the cue-card anchor.
      controller: kind == null ? scroll : null,
      primary: false,
      padding: const EdgeInsets.fromLTRB(2, 4, 2, 16),
      itemCount: count + 1,
      itemBuilder: (context, row) {
        if (row == 0) {
          if (kind != null) {
            return _SectionBreak(p, kind, count: count);
          }
          final cards = ListenableBuilder(
            listenable: p,
            builder: (_, _) => CueDisplay(p, compact: compact),
          );
          // While browsing, a longer live cue should not displace the track
          // under the instructor's finger. Release this size after rotation.
          return LayoutBuilder(
            builder: (context, box) {
              final size = anchor?.cards;
              final fixed = size != null && size.width == box.maxWidth;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: SizedBox(
                  key: cardsKey,
                  height: fixed ? size.height : null,
                  child: fixed
                      ? FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.topCenter,
                          child: SizedBox(width: size.width, child: cards),
                        )
                      : cards,
                ),
              );
            },
          );
        }
        final index = first + row - 1;
        final track = p.queue[index];
        final lead = kind == null && row == 1;
        final cues = _upcoming(index);
        return MotionSize(
          alignment: Alignment.topCenter,
          child: MotionSwap(
            track.entry.song.id,
            panel: true,
            child: Column(
              children: [
                if (kind == null &&
                    row > 1 &&
                    track.kind != p.queue[index - 1].kind)
                  _SectionBreak(p, track.kind),
                TimelineTrack(
                  p,
                  index,
                  expanded: expanded == index && cues.isNotEmpty,
                  cues: cues,
                  lead: lead,
                  actions: actions,
                ),
                if (index == p.lastPre && p.repeatsPre)
                  TextButton.icon(
                    onPressed: p.locked || p.busy ? null : turnOffRepeat,
                    style: TextButton.styleFrom(
                      foregroundColor: sectionColor(
                        PlaylistKind.pre,
                        p.preferences,
                      ),
                    ),
                    icon: const Icon(Icons.repeat_rounded, size: 20),
                    label: const Text('Pre-workout repeats'),
                  ),
              ],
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
