import 'package:flutter/material.dart';
import 'package:cycle_coach/features/create_class/presentation/song_theme.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/features/classes/domain/cue_editing.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/theme/reorder_lift.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';

/// Seek on release only. Do not enqueue platform calls on every pointer event.
class Transport extends StatefulWidget {
  const Transport(this.player, {super.key, this.mark, this.review});
  final ValueChanged<String>? review;
  final RidePlayer player;
  final VoidCallback? mark;
  @override
  State<Transport> createState() => _TransportState();
}

class _TransportState extends State<Transport> {
  double? dragging;
  int? initialMillis;

  Widget _jump(int seconds, bool disabled) {
    final forward = seconds > 0;
    final amount = seconds.abs();
    final label = forward ? '+${amount}s' : '−${amount}s';
    final hint = '${forward ? 'Forward' : 'Back'} $amount seconds';
    final jump = disabled
        ? null
        : () {
            final p = widget.player;
            p.seek(p.position + Duration(seconds: seconds));
          };
    return Tooltip(
      message: hint,
      child: amount == 10
          ? FilledButton.tonal(
              onPressed: jump,
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 56),
                padding: const EdgeInsets.symmetric(horizontal: 6),
                textStyle: digits.copyWith(
                  fontFamily: 'Roboto',
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
            )
          : TextButton(
              onPressed: jump,
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              child: Text(label),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final reviewId = p.reviewId;
    // Keep the manual shortcut from Pre to Workout. At the end of a
    // repeating cooldown, Next returns to its first song.
    final skipTo = p.following ?? p.nextIndex;
    final max = p.length.inMilliseconds.toDouble();
    final disabled = p.busy || p.locked || max <= 0;
    final narrow =
        (MediaQuery.sizeOf(context).width < 355 ||
            p.waiting ||
            MediaQuery.textScalerOf(context).scale(16) > 17) &&
        p.queue.length > 1;
    final label = p.locked
        ? 'Locked'
        : p.playing
        ? 'Pause'
        : p.waiting
        ? 'Continue'
        : p.finished
        ? 'Replay'
        : 'Play';
    final ms = (dragging ?? p.position.inMilliseconds.toDouble()).clamp(
      0.0,
      max > 0 ? max : 1.0,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (p.error != null)
          Row(
            children: [
              Expanded(
                child: Text(
                  p.error!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 13,
                  ),
                ),
              ),
              if (reviewId != null && widget.review != null)
                TextButton(
                  onPressed: disabled || p.checkingTracks
                      ? null
                      : () => widget.review!(reviewId),
                  child: const Text('Review'),
                ),
            ],
          ),
        Row(
          children: [
            Text(
              durationToMMSS(Duration(milliseconds: ms.round())),
              style: digits,
            ),
            Expanded(
              child: Slider(
                value: ms,
                allowedInteraction: p.isSession && p.playing
                    ? SliderInteraction.slideOnly
                    : SliderInteraction.tapAndSlide,
                max: max > 0 ? max : 1.0,
                onChangeStart: (v) => initialMillis = v.round(),
                onChanged: disabled
                    ? null
                    : (v) => setState(() => dragging = v),
                onChangeEnd: (v) {
                  // Flutter also ends a slide-only gesture on a stationary tap.
                  final moved = initialMillis != v.round();
                  initialMillis = null;
                  if (dragging != null) setState(() => dragging = null);
                  if (!disabled && moved) {
                    p.seek(Duration(milliseconds: v.round()));
                  }
                },
              ),
            ),
            Text(
              durationToMMSS(p.length),
              style: digits.copyWith(color: muted),
            ),
          ],
        ),
        if (widget.mark case final mark?) ...[
          Row(
            children: [
              Expanded(child: _jump(-10, disabled)),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: disabled ? null : p.toggle,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(48, 56),
                  ),
                  child: MotionSwap(
                    label,
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: _jump(10, disabled)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: _jump(-5, disabled)),
              Expanded(
                flex: 2,
                child: FilledButton.tonal(
                  onPressed: disabled ? null : mark,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                  ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('Mark cue'),
                  ),
                ),
              ),
              Expanded(child: _jump(5, disabled)),
            ],
          ),
        ] else
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 3,
            runSpacing: 6,
            children: [
              if (p.queue.length > 1)
                IconButton(
                  tooltip: 'Previous track',
                  onPressed: disabled || p.index == 0
                      ? null
                      : () => p.select(p.index - 1, continuePlaying: p.playing),
                  icon: const Icon(Icons.skip_previous_rounded),
                ),
              IconButton(
                tooltip: 'Back 10 seconds',
                onPressed: disabled
                    ? null
                    : () => p.seek(p.position - const Duration(seconds: 10)),
                icon: const Icon(Icons.replay_10_rounded),
              ),
              MotionSize(
                duration: AppMotion.control,
                child: FilledButton.icon(
                  onPressed: disabled ? null : p.toggle,
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.symmetric(horizontal: narrow ? 10 : 16),
                  ),
                  icon: narrow
                      ? null
                      : MotionSwap(
                          (p.busy, p.playing),
                          child: p.busy
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  p.playing ? Icons.pause : Icons.play_arrow,
                                ),
                        ),
                  label: MotionSwap(label, child: Text(label)),
                ),
              ),
              IconButton(
                tooltip: 'Forward 10 seconds',
                onPressed: disabled
                    ? null
                    : () => p.seek(p.position + const Duration(seconds: 10)),
                icon: const Icon(Icons.forward_10_rounded),
              ),
              if (p.queue.length > 1)
                IconButton(
                  tooltip: 'Next track',
                  onPressed: disabled || skipTo == null || skipTo == p.index
                      ? null
                      : () => p.select(skipTo, continuePlaying: p.playing),
                  icon: const Icon(Icons.skip_next_rounded),
                ),
            ],
          ),
      ],
    );
  }
}

/// Tonal controls use the secondary container, independently of the play
/// button, slider, text buttons and focused fields that use primary.
class _CueTheme extends StatelessWidget {
  const _CueTheme({required this.accent, required this.child});
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final scheme = base.colorScheme;
    if (scheme.primary == accent) return child;
    Color tint(double opacity) =>
        Color.alphaBlend(accent.withValues(alpha: opacity), scheme.surface);
    return Theme(
      data: base.copyWith(
        colorScheme: scheme.copyWith(
          primary: accent,
          surfaceTint: accent,
          surfaceContainerHigh: tint(.08),
          surfaceContainerHighest: tint(.14),
          secondaryContainer: tint(.22),
          onSecondaryContainer: Color.lerp(accent, Colors.white, .55),
        ),
      ),
      child: child,
    );
  }
}

Future<CueCard?> cueForm(
  BuildContext context,
  Entry entry,
  Duration position, {
  CueCard? cue,
  bool timeOnly = false,
  RidePlayer? live,
  Color? accent,
}) => showDialog<CueCard>(
  animationStyle: AppMotion.dialog(context),
  context: context,
  barrierDismissible: live == null,
  builder: (_) {
    final form = _CueForm(entry, position, cue, live, timeOnly);
    return accent == null ? form : _CueTheme(accent: accent, child: form);
  },
);

class _CueForm extends StatefulWidget {
  const _CueForm(this.entry, this.position, this.cue, this.live, this.timeOnly);
  final bool timeOnly;
  final RidePlayer? live;
  final Entry entry;
  final Duration position;
  final CueCard? cue;
  @override
  State<_CueForm> createState() => _FormState();
}

class _FormState extends State<_CueForm> {
  late final fallback =
      '${nextCueNumber(widget.entry.cues.where((c) => c.id != widget.cue?.id))}';
  late final title = TextEditingController(text: widget.cue?.title);
  // Snapshot the tap once. Playback can continue while the draft is open.
  late final lastSecond = widget.entry.song.duration > Duration.zero
      ? lastCueSecond(widget.entry.song.duration)
      : 0;
  late int second = (widget.cue?.offset ?? widget.position).inSeconds.clamp(
    0,
    lastSecond,
  );
  late final time = TextEditingController(text: timestamp(second));

  String timestamp(int value) => durationToMMSS(Duration(seconds: value));

  void typeTime(String text) {
    final offset = parseDurationFromMMSS(text);
    setState(() {
      if (offset != null && offset < widget.entry.song.duration) {
        second = offset.inSeconds;
      }
      error = null;
    });
  }

  void slideTime(double value) {
    final text = timestamp(value.round());
    setState(() {
      second = value.round();
      time.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      error = null;
    });
  }

  String? error;
  @override
  void dispose() {
    title.dispose();
    time.dispose();
    super.dispose();
  }

  void save() {
    final offset = parseDurationFromMMSS(time.text);
    final name = widget.timeOnly
        ? widget.cue!.title
        : title.text.trim().isEmpty
        ? fallback
        : title.text.trim();
    if (offset == null || offset >= widget.entry.song.duration) {
      setState(() => error = 'Use mm:ss within the track.');
      return;
    }
    if (widget.entry.cues.any(
      (c) => c.id != widget.cue?.id && c.offset == offset,
    )) {
      setState(() => error = 'A cue already starts at this time.');
      return;
    }
    Navigator.pop(
      context,
      widget.cue?.copyWith(title: name, offset: offset) ??
          CueCard(id: newId(), title: name, offset: offset),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.timeOnly
              ? 'Adjust cue time'
              : widget.cue == null
              ? 'Add cue'
              : 'Edit cue',
        ),
        if (widget.live != null) _PlaybackStatus(widget.live!),
      ],
    ),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!widget.timeOnly) ...[
          TextField(
            controller: title,
            autofocus: widget.cue != null,
            selectAllOnFocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Cue',
              hintText: fallback,
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: time,
          decoration: const InputDecoration(labelText: 'Time (mm:ss)'),
          onChanged: typeTime,
          onSubmitted: (_) => save(),
        ),
        Semantics(
          label: 'Cue time',
          child: SliderTheme(
            data: SliderTheme.of(
              context,
            ).copyWith(tickMarkShape: SliderTickMarkShape.noTickMark),
            child: Slider(
              key: const ValueKey('cue-time-slider'),
              value: second.toDouble(),
              max: lastSecond.toDouble(),
              divisions: lastSecond > 0 ? lastSecond : null,
              label: timestamp(second),
              semanticFormatterCallback: (value) => timestamp(value.round()),
              onChanged: lastSecond > 0 ? slideTime : null,
            ),
          ),
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: save, child: const Text('Save')),
    ],
  );
}

class _PlaybackStatus extends StatelessWidget {
  const _PlaybackStatus(this.p);
  final RidePlayer p;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: p,
    builder: (_, _) {
      final label = p.finished
          ? 'Finished'
          : !p.playing
          ? 'Paused'
          : p.demo
          ? 'Rehearsing'
          : 'Live';
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          children: [
            Icon(
              p.playing ? Icons.graphic_eq : Icons.pause,
              color: aqua,
              size: 16,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '$label · ${p.entry.displayTitle}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: aqua),
              ),
            ),
            Text(
              durationToMMSS(p.length - p.position),
              style: digits.copyWith(fontSize: 13),
            ),
          ],
        ),
      );
    },
  );
}

Future<String?> editSongTheme(
  BuildContext context,
  Entry entry,
  RidePlayer player,
) {
  var value = entry.theme;
  return showDialog<String>(
    animationStyle: AppMotion.dialog(context),
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [const Text('Edit song theme'), _PlaybackStatus(player)],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(entry.song.title),
          Text(entry.song.artist, style: const TextStyle(color: muted)),
          const SizedBox(height: 18),
          SongThemeField(
            initial: entry.theme,
            autofocus: true,
            onChanged: (v) => value = v,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, value.trim()),
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

class CueEditor extends StatelessWidget {
  const CueEditor({super.key, required this.player});
  final RidePlayer player;

  @override
  Widget build(BuildContext context) => _CueTheme(
    accent: sectionColor(player.kind, player.preferences),
    child: _TrackCues(player),
  );
}

class _TrackCues extends StatefulWidget {
  const _TrackCues(this.player);
  final RidePlayer player;
  @override
  State<_TrackCues> createState() => _TrackCuesState();
}

class _TrackCuesState extends State<_TrackCues> with WidgetsBindingObserver {
  RidePlayer get p => widget.player;
  Color get accent => Theme.of(context).colorScheme.primary;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    nameController.dispose();
    p.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      p.interrupt();
    }
  }

  String? selectedId;
  Duration? pendingSeek;
  bool seeking = false;

  // Keep every one-second edit even if a previous MusicKit seek hasn't
  // completed. Only the final preview position needs to be sent next.
  Future<void> seekCue(Duration position) async {
    pendingSeek = position;
    if (seeking) return;
    seeking = true;
    try {
      while (mounted && pendingSeek != null) {
        final next = pendingSeek!;
        pendingSeek = null;
        await p.seek(next);
      }
    } finally {
      seeking = false;
    }
  }

  void selectCue(CueCard cue) {
    setState(() {
      selectedId = cue.id;
      feedback = null;
    });
    seekCue(cue.offset);
  }

  Duration? shiftedTime(int index, int by) {
    final cues = p.entry.cues;
    final second = cues[index].offset.inSeconds + by;
    if (second < 0 || second > lastCueSecond(p.length)) return null;
    if (index > 0 && second <= cues[index - 1].offset.inSeconds) return null;
    if (index + 1 < cues.length && second >= cues[index + 1].offset.inSeconds) {
      return null;
    }
    return Duration(seconds: second);
  }

  void nudge(String id, int by) {
    final cues = p.entry.cues;
    final index = cues.indexWhere((c) => c.id == id);
    if (index < 0 || selectedId != id) return;
    final offset = shiftedTime(index, by);
    if (offset == null) return;
    applyCues(List.of(cues)..[index] = cues[index].copyWith(offset: offset));
    seekCue(offset);
  }

  int nextNumber = 1;
  String? feedback;

  void applyCues(List<CueCard> cues, {String? message}) {
    setState(() {
      feedback = message;
      if (!cues.any((c) => c.id == selectedId)) selectedId = null;
      p.updateEntry(p.entry.withCues(cues));
    });
  }

  void mark() {
    final last = lastCueSecond(p.length);
    if (last < 0) return;
    final offset = Duration(seconds: p.position.inSeconds.clamp(0, last));
    final time = durationToMMSS(offset);
    final cues = p.entry.cues;
    if (cues.any((c) => c.offset.inSeconds == offset.inSeconds)) {
      setState(() => feedback = 'Already marked at $time');
      return;
    }
    final number = nextCueNumber(cues, start: nextNumber);
    nextNumber = number + 1;
    applyCues([
      ...cues,
      CueCard(id: newId(), title: '$number', offset: offset),
    ], message: 'Marked $number at $time');
  }

  Future<void> removeCue(CueCard cue) async {
    if (!await confirm(
          context,
          'Delete cue?',
          cue.title,
          'Delete',
          destructive: true,
        ) ||
        !mounted) {
      return;
    }
    applyCues(p.entry.cues.where((c) => c.id != cue.id).toList());
  }

  void reorder(int from, int gap) {
    final to = gap > from ? gap - 1 : gap;
    if (from == to) return;
    final cues = p.entry.cues;
    final result = moveCue(cues, from, to, p.length);
    if (result == null) {
      notice(
        context,
        'Check for duplicate times or cues past the song end before moving.',
      );
      return;
    }
    final time = durationToMMSS(result.cues[to].offset);
    applyCues(
      result.cues,
      message: result.shifted == 0
          ? 'Moved to $time'
          : 'Moved to $time · ${result.shifted} shifted',
    );
  }

  final nameController = TextEditingController();
  String? renaming;

  void rename(CueCard cue) {
    finishRename();
    nameController.value = TextEditingValue(
      text: cue.title,
      selection: TextSelection(baseOffset: 0, extentOffset: cue.title.length),
    );
    setState(() {
      renaming = cue.id;
      feedback = null;
    });
  }

  void finishRename({bool cancel = false}) {
    final id = renaming;
    if (id == null) return;
    final name = nameController.text.trim();
    final cues = p.entry.cues;
    final i = cues.indexWhere((c) => c.id == id);
    setState(() => renaming = null);
    // An empty field leaves the existing number or name intact.
    if (cancel || i < 0 || name.isEmpty || name == cues[i].title) return;
    applyCues(List.of(cues)..[i] = cues[i].copyWith(title: name));
  }

  void done() {
    finishRename();
    Navigator.pop(context, p.entry);
  }

  Future<void> adjustTime(CueCard existing) async {
    final result = await cueForm(
      context,
      p.entry,
      p.position,
      cue: existing,
      timeOnly: true,
    );
    if (result == null || !mounted) return;
    applyCues([for (final c in p.entry.cues) c.id == existing.id ? result : c]);
  }

  @override
  Widget build(BuildContext context) => PopScope<Entry>(
    canPop: renaming == null,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) finishRename();
    },
    child: Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: done),
        title: const Text('Track cues'),
        actions: [TextButton(onPressed: done, child: const Text('Done'))],
      ),
      body: PageBody(
        child: ReorderableListView.builder(
          padding: const EdgeInsets.all(18),
          buildDefaultDragHandles: false,
          onReorder: reorder,
          proxyDecorator: (child, _, animation) => ReorderLift.proxy(
            child,
            animation,
            accent: accent,
            key: const ValueKey('moving-cue'),
          ),
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(p.entry.displayTitle, style: heading),
              if (!p.demo || p.entry.theme.isNotEmpty)
                Text(
                  p.entry.displaySubtitle,
                  style: const TextStyle(color: muted),
                ),
              const SizedBox(height: 12),
              if (p.demo)
                Text('Silent rehearsal', style: TextStyle(color: accent)),
              ListenableBuilder(
                listenable: p,
                builder: (context, _) => Transport(p, mark: mark),
              ),
              const Divider(),
              if (p.entry.cues.isNotEmpty)
                Semantics(
                  liveRegion: true,
                  child: MotionSwap(
                    feedback,
                    child: Text(
                      feedback ?? cueCount(p.entry.cues.length),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: feedback == null ? muted : accent,
                      ),
                    ),
                  ),
                ),
              if (p.entry.cues.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Text(
                    'Seek to a point in the track and tap Mark cue.',
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
          itemCount: p.entry.cues.length,
          itemBuilder: (context, index) {
            final c = p.entry.cues[index];
            final movable = p.entry.cues.length > 1;
            final selected = c.id == selectedId;
            return MotionSize(
              key: ValueKey(c.id),
              alignment: Alignment.topCenter,
              duration: AppMotion.control,
              child: renaming == c.id
                  ? _InlineCueName(
                      controller: nameController,
                      offset: c.offset,
                      onSave: () => finishRename(),
                      onCancel: () => finishRename(cancel: true),
                    )
                  : Material(
                      color: selected
                          ? accent.withValues(alpha: .07)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      child: ListTile(
                        contentPadding: EdgeInsets.only(left: movable ? 0 : 12),
                        horizontalTitleGap: 4,
                        minLeadingWidth: 0,
                        leading: movable
                            ? ReorderableDragStartListener(
                                index: index,
                                child: const SizedBox.square(
                                  dimension: 44,
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Icon(
                                      Icons.drag_handle,
                                      color: muted,
                                      semanticLabel: 'Drag to reorder cue',
                                    ),
                                  ),
                                ),
                              )
                            : null,
                        onTap: () => selectCue(c),
                        title: ReorderableDelayedDragStartListener(
                          enabled: movable,
                          index: index,
                          child: Text(c.title),
                        ),
                        subtitle: selected
                            ? _CueTiming(
                                offset: c.offset,
                                adjust: () => adjustTime(c),
                                earlier: shiftedTime(index, -1) == null
                                    ? null
                                    : () => nudge(c.id, -1),
                                later: shiftedTime(index, 1) == null
                                    ? null
                                    : () => nudge(c.id, 1),
                              )
                            : Text(durationToMMSS(c.offset), style: digits),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit cue',
                              onPressed: () => rename(c),
                              icon: const Icon(Icons.edit_outlined),
                            ),
                            IconButton(
                              tooltip: 'Delete cue',
                              onPressed: () => removeCue(c),
                              color: Theme.of(context).colorScheme.error,
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ),
                    ),
            );
          },
        ),
      ),
    ),
  );
}

class _InlineCueName extends StatelessWidget {
  const _InlineCueName({
    required this.controller,
    required this.offset,
    required this.onSave,
    required this.onCancel,
  });
  final TextEditingController controller;
  final Duration offset;
  final VoidCallback onSave, onCancel;

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: true,
              selectAllOnFocus: true,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: 'Cue at ${durationToMMSS(offset)}',
                isDense: true,
              ),
              onSubmitted: (_) => onSave(),
              onTapOutside: (_) => onSave(),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Cancel rename',
            onPressed: onCancel,
          ),
          IconButton.filled(
            icon: const Icon(Icons.check),
            tooltip: 'Save cue name',
            onPressed: onSave,
          ),
        ],
      ),
    ),
  );
}

class _CueTiming extends StatelessWidget {
  const _CueTiming({
    required this.offset,
    required this.adjust,
    required this.earlier,
    required this.later,
  });
  final Duration offset;
  final VoidCallback adjust;
  final VoidCallback? earlier, later;

  Widget step(bool forward, Color accent) => Tooltip(
    message: forward
        ? 'Move cue later by 1 second'
        : 'Move cue earlier by 1 second',
    child: TextButton(
      onPressed: forward ? later : earlier,
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: accent.withValues(alpha: .09),
      ),
      child: Text(
        forward ? '+1' : '−1',
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        step(false, accent),
        Flexible(
          child: Tooltip(
            message: 'Adjust cue time',
            child: TextButton(
              onPressed: adjust,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                minimumSize: const Size(56, 44),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  durationToMMSS(offset),
                  style: digits.copyWith(
                    color: accent,
                    decoration: TextDecoration.underline,
                    decorationColor: accent,
                  ),
                ),
              ),
            ),
          ),
        ),
        step(true, accent),
      ],
    );
  }
}
