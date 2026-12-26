import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'package:cycle_coach/features/create_class/presentation/music_tile.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';

typedef EditCue = void Function(int index, CueCard? cue);

/// Callbacks are bound to the placement in the session queue, even when a
/// different song starts while the editor is open.
class TrackActions {
  TrackActions({
    required this.toggle,
    required this.review,
    required this.play,
    required this.edit,
    required this.remove,
    required this.theme,
  });
  final ValueChanged<int> toggle, play;
  final ValueChanged<String> review;
  final ValueChanged<int>? theme;
  final EditCue? edit, remove;

  Widget? cueMenu(BuildContext context, int index, CueCard cue) => edit == null
      ? null
      : PopupMenuButton<String>(
          popUpAnimationStyle: AppMotion.menu(context),
          tooltip: 'Cue options',
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'edit', child: Text('Edit cue')),
            PopupMenuItem(value: 'remove', child: Text('Delete cue')),
          ],
          onSelected: (s) =>
              s == 'edit' ? edit?.call(index, cue) : remove?.call(index, cue),
        );

  // This object belongs to one build of the timeline. Measure the visible
  // disclosure at tap time, even if its opening animation is still running.
  ({int index, BuildContext body})? _open;

  void toggleRow(BuildContext row, int index) {
    final old = _open;
    if (old != null && old.index < index && old.body.mounted) {
      final position = Scrollable.of(row).position;
      final box = row.findRenderObject()!;
      final top = RenderAbstractViewport.of(
        box,
      ).getOffsetToReveal(box, 0).offset;
      final newTop = top - (old.body.size?.height ?? 0);
      if (position.pixels > position.minScrollExtent &&
          newTop < position.pixels) {
        // Keep the new heading visible as a tall list above it collapses.
        final target = (newTop - 12).clamp(
          position.minScrollExtent,
          position.pixels,
        );
        if (MediaQuery.disableAnimationsOf(row)) {
          position.jumpTo(target);
        } else {
          position.animateTo(
            target,
            duration: AppMotion.expand,
            curve: AppMotion.ease,
          );
        }
      }
    }
    toggle(index);
  }
}

/// Only the timer listens to clock ticks. Seeking and pausing leave the
/// disclosure, buttons and artwork in place.
class TrackCountdown extends StatelessWidget {
  const TrackCountdown(this.player, {required this.color, super.key});

  final RidePlayer player;
  final Color color;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: player,
    builder: (context, _) {
      final left = player.length - player.position;
      final time = durationToMMSS(
        Duration(seconds: (left.inMilliseconds / 1000).ceil()),
      );
      final manual = player.boundary == Boundary.hold;
      return Text.rich(
        TextSpan(
          style: digits.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
            fontSize: 21,
          ),
          children: [
            if (!manual)
              const TextSpan(text: 'in ', style: TextStyle(fontSize: 13)),
            TextSpan(text: time),
            if (manual)
              const TextSpan(text: ' left', style: TextStyle(fontSize: 13)),
          ],
        ),
        semanticsLabel: manual ? 'Current song ends in $time' : 'In $time',
      );
    },
  );
}

// The same artwork policy applies before Play and in the live countdown.
TrackArtwork? timelineArtwork(
  BuildContext context,
  RidePlayer player,
  int index,
) {
  final entry = player.queue[index].entry;
  final device = player.music.device;
  if (!player.preferences.get(Pref.artwork) ||
      player.disconnected ||
      player.silent ||
      entry.song.source != player.music.source ||
      device == null ||
      MediaQuery.sizeOf(context).width < 360) {
    return null;
  }
  return TrackArtwork(
    key: ValueKey((entry.song.id, entry.librarySongId, device)),
    entry: entry,
    device: device,
  );
}

/// Shared by the continuous timeline and the full section browser.
class TimelineTrack extends StatelessWidget {
  const TimelineTrack(
    this.p,
    this.index, {
    super.key,
    required this.expanded,
    required this.actions,
    required this.cues,
    required this.lead,
    required this.highlighted,
    this.headerInPanel = false,
  });
  final RidePlayer p;
  final int index;
  final bool expanded;
  final TrackActions actions;
  final List<CueCard> cues;
  final bool lead, highlighted, headerInPanel;

  @override
  Widget build(BuildContext context) {
    final q = p.queue[index];
    final e = q.entry;
    final live = index == p.index;
    final expandable = cues.isNotEmpty;
    final cueSummary = lead && live && p.hasStarted
        ? (cues.length == 1 ? '1 more cue' : '${cues.length} more cues')
        : cueCount(cues.length);
    final accent = sectionColor(q.kind, p.preferences);
    final canEdit = actions.edit != null;
    final number = index - p.first(q.kind) + 1;
    final upNext = highlighted && index == p.nextIndex && index > p.index;
    final artwork = highlighted ? timelineArtwork(context, p, index) : null;
    final color = expanded || live ? accent : muted;
    final duration = AppMotion.duration(context, AppMotion.expand);
    // Fold the full row into the panel without unmounting its disclosure.
    final folded = headerInPanel && !expanded;
    return AnimatedContainer(
      duration: duration,
      curve: AppMotion.ease,
      margin: EdgeInsets.only(bottom: folded ? 0 : 8),
      decoration: BoxDecoration(
        color: live
            ? Color.alphaBlend(accent.withValues(alpha: .065), panel)
            : highlighted
            ? ink
            : panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          width: folded ? 0 : 1,
          color: live || expanded
              ? accent.withValues(alpha: .58)
              : highlighted
              ? accent.withValues(alpha: .36)
              : Colors.transparent,
        ),
      ),
      child: Column(
        children: [
          MotionReveal(
            open: !headerInPanel,
            child: Semantics(
              expanded: expandable ? expanded : null,
              child: InkWell(
                onTap: expandable
                    ? () => actions.toggleRow(context, index)
                    : null,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 11, 8, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      MotionReveal(
                        open: highlighted,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              Icon(
                                live
                                    ? Icons.graphic_eq
                                    : Icons.queue_music_rounded,
                                color: accent,
                                size: 18,
                              ),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  live
                                      ? 'CURRENT TRACK'
                                      : index < p.index
                                      ? 'PLAYED'
                                      : q.kind != p.kind
                                      ? 'NEXT SECTION'
                                      : 'NEXT TRACK',
                                  style: accentLabel.copyWith(color: accent),
                                ),
                              ),
                              // Keep this line the same height if the live song
                              // catches up while the rider is browsing ahead.
                              Flexible(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Visibility.maintain(
                                      visible: upNext,
                                      child: TrackCountdown(p, color: accent),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          MotionSize(
                            alignment: Alignment.centerLeft,
                            child:
                                artwork ??
                                SizedBox(
                                  width: 24,
                                  child: MotionSwap(
                                    live,
                                    child: live
                                        ? LiveLevelIndicator(p, accent)
                                        : Text(
                                            '$number',
                                            style: digits.copyWith(
                                              color: color,
                                            ),
                                          ),
                                  ),
                                ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                MotionSize(
                                  alignment: Alignment.topLeft,
                                  child: AnimatedDefaultTextStyle(
                                    duration: duration,
                                    curve: AppMotion.ease,
                                    style: DefaultTextStyle.of(context).style
                                        .copyWith(
                                          fontWeight: FontWeight.w700,
                                          fontSize: lead
                                              ? 20
                                              : highlighted
                                              ? 18
                                              : 16,
                                          color: live ? accent : Colors.white,
                                        ),
                                    child: Text(
                                      e.displayTitle,
                                      maxLines: expanded ? null : 2,
                                      overflow: expanded
                                          ? null
                                          : TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                                Text(
                                  e.displaySubtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: muted,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                AnimatedDefaultTextStyle(
                                  duration: duration,
                                  style: DefaultTextStyle.of(
                                    context,
                                  ).style.copyWith(fontSize: 12, color: color),
                                  child: Text(
                                    expandable
                                        ? '${durationToMMSS(e.song.duration)}   ·   $cueSummary'
                                        : durationToMMSS(e.song.duration),
                                  ),
                                ),
                                if (upNext && p.boundary == Boundary.hold)
                                  Text(
                                    'Manual start',
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: 13,
                                    ),
                                  ),
                                if (p.trackProblems[e.song.id]
                                    case final issue?)
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        issue,
                                        style: const TextStyle(
                                          color: Colors.amber,
                                          fontSize: 13,
                                        ),
                                      ),
                                      if (p.issueFor(e.song.id)
                                          case final problem? when !p.playing)
                                        TextButton(
                                          onPressed:
                                              p.busy ||
                                                  p.locked ||
                                                  p.checkingTracks
                                              ? null
                                              : () => actions.review(e.song.id),
                                          child: Text(
                                            problem.canChoose && canEdit
                                                ? 'Choose copy'
                                                : 'Details',
                                          ),
                                        ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                          MotionSize(
                            alignment: Alignment.centerRight,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (canEdit && !expandable)
                                  PopupMenuButton<String>(
                                    popUpAnimationStyle: AppMotion.menu(
                                      context,
                                    ),
                                    tooltip: 'Edit song',
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 19,
                                    ),
                                    itemBuilder: (_) => [
                                      PopupMenuItem(
                                        value: 'cue',
                                        child: Text(
                                          live ? 'Mark cue' : 'Add cue',
                                        ),
                                      ),
                                      const PopupMenuItem(
                                        value: 'theme',
                                        child: Text('Edit theme'),
                                      ),
                                    ],
                                    onSelected: (item) => item == 'cue'
                                        ? actions.edit?.call(index, null)
                                        : actions.theme?.call(index),
                                  )
                                else if (canEdit && lead)
                                  IconButton(
                                    tooltip: 'Edit song theme',
                                    onPressed: () => actions.theme?.call(index),
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 19,
                                    ),
                                  ),
                                if (expandable)
                                  AnimatedRotation(
                                    turns: expanded ? .5 : 0,
                                    duration: duration,
                                    curve: AppMotion.ease,
                                    child: Icon(
                                      Icons.expand_more,
                                      color: color,
                                    ),
                                  )
                                else if (!live)
                                  IconButton(
                                    tooltip: 'Play this track',
                                    onPressed: p.locked || p.busy
                                        ? null
                                        : () => actions.play(index),
                                    icon: Icon(
                                      Icons.play_circle_outline,
                                      color: p.locked || p.busy ? null : accent,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (expandable || lead)
            Builder(
              builder: (body) {
                if (expanded) actions._open = (index: index, body: body);
                return MotionReveal(
                  open: expanded,
                  child: Builder(
                    builder: (context) => _details(context, accent),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _details(BuildContext context, Color accent) {
    final live = index == p.index;
    final canEdit = actions.edit != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 1),
          if (canEdit)
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (lead)
                  const Text('UPCOMING CUES', style: accentLabel)
                else
                  TextButton.icon(
                    onPressed: () => actions.theme?.call(index),
                    icon: const Icon(Icons.flag_outlined, size: 16),
                    label: const Text('Edit theme'),
                  ),
                TextButton.icon(
                  onPressed: () => actions.edit!(index, null),
                  icon: const Icon(Icons.add, size: 17),
                  label: Text(live ? 'Mark cue' : 'Add cue'),
                ),
              ],
            )
          else if (lead)
            const Padding(
              padding: EdgeInsets.only(top: 10, bottom: 2),
              child: Text('UPCOMING CUES', style: accentLabel),
            ),
          if (!live)
            OutlinedButton.icon(
              onPressed: p.locked || p.busy ? null : () => actions.play(index),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Play this track'),
            ),
          if (lead)
            _UpcomingCues(
              cues,
              (cue) => _cue(context, cue, accent),
              animate:
                  !MediaQuery.disableAnimationsOf(context) &&
                  p.preferences.get(Pref.animate),
            )
          else
            // The first instruction is already visible in the countdown.
            for (final cue in headerInPanel ? cues.skip(1) : cues)
              _cue(context, cue, accent),
        ],
      ),
    );
  }

  Widget _cue(BuildContext context, CueCard cue, Color accent) => ListTile(
    key: ValueKey('cue-${p.queue[index].entry.song.id}-${cue.id}'),
    contentPadding: EdgeInsets.zero,
    dense: true,
    leading: Text(
      durationToMMSS(cue.offset),
      style: digits.copyWith(color: accent),
    ),
    title: Text(cue.title),
    onTap: actions.edit == null ? null : () => actions.edit!(index, cue),
    trailing: actions.cueMenu(context, index, cue),
  );
}

/// Animate only the row that was consumed. Rebuild directly for a seek,
/// a changed cue list or a jump over several cues.
class _UpcomingCues extends StatefulWidget {
  const _UpcomingCues(this.cues, this.row, {required this.animate});
  final List<CueCard> cues;
  final Widget Function(CueCard) row;
  final bool animate;
  @override
  State<_UpcomingCues> createState() => _UpcomingCuesState();
}

class _UpcomingCuesState extends State<_UpcomingCues> {
  var list = GlobalKey<AnimatedListState>();

  @override
  void didUpdateWidget(_UpcomingCues oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.cues, after = widget.cues;
    if (before.length == after.length) return;
    if (widget.animate &&
        list.currentState != null &&
        before.length == after.length + 1 &&
        (after.isEmpty || before[1].id == after.first.id)) {
      final outgoing = oldWidget.row(before.first);
      list.currentState!.removeItem(
        0,
        (_, animation) => SizeTransition(
          sizeFactor: animation.drive(CurveTween(curve: AppMotion.ease)),
          axisAlignment: 1,
          child: FadeTransition(
            opacity: animation,
            child: IgnorePointer(child: outgoing),
          ),
        ),
        duration: AppMotion.advance,
      );
    } else {
      list = GlobalKey<AnimatedListState>();
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedList(
    key: list,
    primary: false,
    physics: const NeverScrollableScrollPhysics(),
    shrinkWrap: true,
    padding: EdgeInsets.zero,
    initialItemCount: widget.cues.length,
    itemBuilder: (_, i, _) => widget.row(widget.cues[i]),
  );
}

/// Sample the playback clock so the bars pause with the song. No extra ticker
/// runs for offscreen rows or for people who have requested reduced motion.
class LiveLevelIndicator extends StatelessWidget {
  const LiveLevelIndicator(this.p, this.accent, {super.key});
  final RidePlayer p;
  final Color accent;
  @override
  Widget build(BuildContext context) {
    if (!p.playing || MediaQuery.disableAnimationsOf(context)) {
      return Icon(
        Icons.graphic_eq,
        size: 21,
        color: accent,
        semanticLabel: 'Live track',
      );
    }
    return Semantics(
      label: 'Live track',
      child: ListenableBuilder(
        listenable: p,
        builder: (_, _) {
          const levels = [7.0, 16.0, 11.0, 20.0, 9.0, 14.0, 6.0];
          final phase = p.position.inMilliseconds ~/ 250;
          return SizedBox(
            height: 22,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (int i = 0; i < 4; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeInOut,
                    width: 3,
                    height: levels[(phase + i * 2) % levels.length],
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
